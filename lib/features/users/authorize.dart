import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/security/pin_hash.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../data/repositories/pin_repository.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart' show formatLockTime;
import 'permission_labels.dart';
import 'user_session.dart';

/// How an action was allowed.
class Approval {
  const Approval({this.approvedByUserId, this.approvedByName});

  /// The signed-in user may do it themselves (or the shop has no users).
  static const Approval own = Approval();

  /// The manager who allowed it with their PIN; null = nobody had to.
  final int? approvedByUserId;
  final String? approvedByName;

  bool get byManager => approvedByUserId != null;
}

/// Whether whoever is signed in may do [permission] — without asking
/// anybody. Always true in a shop without users (but for products and
/// prices on a counter the main device closed them on:
/// `UserSession.allows`). For what a screen shows or hides; an ACTION goes
/// through [authorize].
bool userMay(BuildContext context, Permission permission) =>
    ProviderScope.containerOf(context, listen: false)
        .read(userSessionProvider)
        .allows(permission);

/// [userMay] for a page two permissions open (the debts: "open the debts"
/// or "take payments").
bool userMayAny(BuildContext context, Iterable<Permission> permissions) =>
    ProviderScope.containerOf(context, listen: false)
        .read(userSessionProvider)
        .allowsAny(permissions);

/// How much of the list [area] whoever is signed in sees.
ListScope listScopeOf(BuildContext context, ScopeArea area) =>
    ProviderScope.containerOf(context, listen: false)
        .read(userSessionProvider)
        .listScope(area);

/// THE PERMISSION CHECK IN FRONT OF AN ACTION (app 1.3.0).
///
/// - A shop without users: true, nothing is asked — every gate that existed
///   before users did (the shop PIN) is still where it was, in front of
///   this. (One exception, app 1.4.5: on a COUNTER, products and prices
///   while the main device has switched them off for the other devices —
///   said in plain words, answered false; no PIN changes it.)
/// - The signed-in user's role has [permission]: true, nothing is asked —
///   but for the owner's part of the app and the card codes when they
///   entered their PIN long ago ([OwnPinDialog], `UserSession.needsOwnPin`).
/// - It has not: the user is told, and can ASK A MANAGER — someone whose
///   role has the permission enters their own PIN, once, for this one
///   action. That is written to the audit log with both names
///   (`MANAGER_OVERRIDE`); whatever the action records stays the work of
///   the user who is signed in.
///
/// [permission] null = an action only an Owner does.
///
/// [detail]: one more line for whoever is asked ("Discount 15 %").
/// [discountBp]: the action is a discount of that size — the signed-in
/// user's own maximum decides, and only a manager whose maximum covers it
/// can allow it (`Permission.discount` is implied).
///
/// SEVERAL DEVICES: on a CLIENT of a shop, what a few permissions allow is
/// changed on the main device only ([_hubOnlyOnClient]) — whoever is
/// signed in, and no manager's PIN makes it otherwise. The screens show
/// those things greyed under "Changed on the main device only" BEFORE
/// anybody tries (`HubOnly`); this check is the net under them: it says so
/// in plain words and answers false, and the repositories and the database
/// refuse the same underneath.
/// [opensAScreen] = this check stands in front of a SCREEN (the PIN gates
/// of `requirePin`), not of a change: a client still looks at the debts,
/// the expenses, the users — so nothing is refused there.
/// [allDevices] = the one thing [permission] allows that a client does too
/// (opening a stocktake, app 2.0.5: the main device still applies it).
Future<bool> authorize(
  BuildContext context,
  Permission? permission, {
  String? detail,
  int? discountBp,
  bool opensAScreen = false,
  bool allDevices = false,
}) async {
  final hubOnly = permission == null || allDevices
      ? null
      : _hubOnlyOnClient[permission];
  if (hubOnly != null && !opensAScreen && DeviceGate.isClient) {
    showDeviceRefusal(context, HubOnlyException(hubOnly));
    return false;
  }
  return await authorizeBy(
        context,
        permission,
        detail: detail,
        discountBp: discountBp,
      ) !=
      null;
}

/// [authorize], saying WHO allowed it: null = refused; otherwise an
/// [Approval] — with the manager's id when one had to step in (a cash
/// movement keeps it).
Future<Approval?> authorizeBy(
  BuildContext context,
  Permission? permission, {
  String? detail,
  int? discountBp,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final session = container.read(userSessionProvider);
  if (refusedOnFieldPhone(context, permission)) return null;
  if (!session.multiUser) {
    if (permission == null || session.allows(permission)) return Approval.own;
    // A counter of a shop without users, and the main device keeps
    // products and prices, or counting stock, to itself.
    if (countersStockPermissions.contains(permission)) {
      showCountersStockOff(context);
    } else {
      showCountersCatalogOff(context);
    }
    return null;
  }
  final allowed = discountBp != null
      ? session.maxDiscountBp >= discountBp
      : permission == null
          ? session.isOwner
          : session.allows(permission);
  if (allowed && session.needsOwnPin(permission)) {
    // REMEMBERED SINCE A WHILE (app 1.4.6): the owner's part of the app and
    // the card codes are not open to whoever picked the phone up.
    if (!context.mounted) return null;
    final entered = await showDialog<bool>(
      context: context,
      builder: (_) => const OwnPinDialog(),
    );
    return entered == true ? Approval.own : null;
  }
  if (allowed) return Approval.own;
  if (!context.mounted) return null;
  return showDialog<Approval>(
    context: context,
    builder: (_) => ManagerOverrideDialog(
      permission: permission,
      detail: detail,
      discountBp: discountBp,
    ),
  );
}

/// Says that this is a distributor's phone and holds nothing of what
/// [permission] opens (app 2.0.7) — costs, profit, suppliers. False (and
/// nothing is said) for every other permission and device. No PIN is
/// offered: there is nothing to open.
bool refusedOnFieldPhone(BuildContext context, Permission? permission) {
  if (!DeviceGate.isField || !fieldPhonePermissions.contains(permission)) {
    return false;
  }
  showDeviceRefusal(context, const HubOnlyException(HubOnlyReason.fieldPhone));
  return true;
}

/// What a CLIENT never does, whatever the user's role says — the
/// permission, and what the seller is told.
///
/// APP 1.4.1: a client's work goes up to the main device, so most of what
/// 1.4.0 kept from it is a client's again, by the same permissions as on
/// any device — selling on credit, taking and correcting debt payments,
/// products and their prices, customers, expenses, its own shifts and
/// their cash (closing another USER's shift of this device and a cash
/// adjustment are `manageShifts`: a client's too). What is left here is
/// what rewrites the whole shop: deleting invoices, the bulk price and cost
/// tools, users and roles. The screens do not offer these on a client at
/// all (`HubOnly`, `HubOnlyBanner`); this map is the net under them.
const Map<Permission, HubOnlyReason> _hubOnlyOnClient = {
  Permission.deleteInvoices: HubOnlyReason.deleteInvoices,
  Permission.bulkPriceCost: HubOnlyReason.generic,
  Permission.manageUsers: HubOnlyReason.generic,
  // A stocktake is reviewed and applied on the main device (app 2.0.2);
  // opening one is asked with `allDevices` (app 2.0.5).
  Permission.approveStocktake: HubOnlyReason.generic,
};

/// "Adding products and changing their prices is switched off for this
/// device" — and where it is switched on.
void showCountersCatalogOff(BuildContext context) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const ValueKey('counters-catalog-off'),
        content: Text(AppLocalizations.of(context).prmCountersCatalogOff),
      ),
    );
}

/// "Counting stock is switched off for this device" (app 2.0.0).
void showCountersStockOff(BuildContext context) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const ValueKey('counters-stock-off'),
        content: Text(AppLocalizations.of(context).stkCountersOff),
      ),
    );
}

/// Digits only — Western, Arabic-Indic or Persian.
final _pinDigits = FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]'));

/// "You may not do this" — and the way on: a manager's PIN, once.
///
/// Pops an [Approval] naming the manager when their PIN was right, null
/// when the dialog is closed. The manager's wrong attempts count against
/// THEIR lock-out, like on the sign-in screen.
class ManagerOverrideDialog extends ConsumerStatefulWidget {
  const ManagerOverrideDialog({
    super.key,
    required this.permission,
    this.detail,
    this.discountBp,
  });

  /// What was asked for; null = an Owner's action.
  final Permission? permission;

  /// One more line under the message: what exactly is being allowed.
  final String? detail;

  /// A discount of this size (basis points of the subtotal): only the
  /// users whose own maximum covers it are offered.
  final int? discountBp;

  @override
  ConsumerState<ManagerOverrideDialog> createState() =>
      _ManagerOverrideDialogState();
}

class _ManagerOverrideDialogState extends ConsumerState<ManagerOverrideDialog> {
  final _pin = TextEditingController();
  int? _approverId;
  String? _error;
  bool _checking = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _allow(List<AppUser> approvers) async {
    if (_checking || approvers.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final approver = approvers.firstWhere(
      (u) => u.id == _approverId,
      orElse: () => approvers.first,
    );
    final pin = _pin.text;
    if (!isValidPin(pin)) {
      setState(() => _error = l10n.pinInvalid);
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final asker = container.read(userSessionProvider).current;
    setState(() {
      _checking = true;
      _error = null;
    });
    final result =
        await container.read(userRepositoryProvider).verifyPin(approver.id!, pin);
    switch (result) {
      case PinCorrect():
        await container.read(auditRepositoryProvider).log(
          AuditAction.managerOverride,
          entityType: 'user',
          entityId: asker?.id,
          details: {
            'permission': widget.permission?.wire ?? 'owner',
            'user': asker?.name,
            'approved_by': approver.name,
            // (the log drops what is null)
            'discount_bp': widget.discountBp,
          },
        );
        container.invalidate(auditLogProvider);
        if (mounted) {
          Navigator.of(context).pop(
            Approval(
              approvedByUserId: approver.id,
              approvedByName: approver.name,
            ),
          );
        }
      case PinWrong(:final attemptsLeft):
        if (!mounted) return;
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinWrong(attemptsLeft);
        });
      case PinLocked(:final remaining):
        if (!mounted) return;
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinLocked(
            formatLockTime(remaining),
          );
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final session = ref.watch(userSessionProvider);
    final permission = widget.permission;
    final approvers = session.approversFor(
      permission,
      discountBp: widget.discountBp,
    );
    final chosen = approvers.any((u) => u.id == _approverId)
        ? _approverId
        : (approvers.isEmpty ? null : approvers.first.id);
    final chosenName = approvers
        .where((u) => u.id == chosen)
        .map((u) => u.name)
        .firstWhere((_) => true, orElse: () => '');

    return AlertDialog(
      key: const ValueKey('manager-override-dialog'),
      scrollable: true,
      title: Text(l10n.overrideTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            permission == null
                ? l10n.overrideOwnerOnly
                : l10n.overrideMessage(
                    session.current?.name ?? '',
                    permissionLabel(l10n, permission),
                  ),
            key: const ValueKey('manager-override-message'),
          ),
          if (widget.detail != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.detail!,
              key: const ValueKey('manager-override-detail'),
              style: theme.textTheme.titleSmall,
            ),
          ],
          if (approvers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(l10n.overrideHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            InputDecorator(
              decoration: InputDecoration(labelText: l10n.overrideApprover),
              child: DropdownButton<int>(
                key: const ValueKey('manager-override-approver'),
                value: chosen,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final user in approvers)
                    DropdownMenuItem(
                      value: user.id,
                      child: Text(
                        '${user.name} · '
                        '${roleLabel(l10n, session.roleOf(user))}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _checking
                    ? null
                    : (value) => setState(() {
                          _approverId = value;
                          _error = null;
                          _pin.clear();
                        }),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('manager-override-pin'),
              controller: _pin,
              // Ready to type, on a keyboard too, like the own PIN's window.
              autofocus: true,
              enabled: !_checking,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textDirection: TextDirection.ltr,
              maxLength: pinMaxLength,
              inputFormatters: [_pinDigits],
              onSubmitted: (_) => _allow(approvers),
              decoration: InputDecoration(
                labelText: l10n.userLoginPin(chosenName),
                errorText: _error,
                errorMaxLines: 3,
                counterText: '',
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('manager-override-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        if (approvers.isNotEmpty)
          FilledButton(
            key: const ValueKey('manager-override-allow'),
            onPressed: _checking ? null : () => _allow(approvers),
            child: Text(l10n.overrideAllow),
          ),
      ],
    );
  }
}

/// THE SIGNED-IN USER'S OWN PIN AGAIN (app 1.4.6): this device remembered
/// them, and what they want to open is the owner's part of the app or a
/// card code (`UserSession.needsOwnPin`). Wrong attempts count as on the
/// sign-in screen. Pops true once it was entered.
class OwnPinDialog extends ConsumerStatefulWidget {
  const OwnPinDialog({super.key});

  @override
  ConsumerState<OwnPinDialog> createState() => _OwnPinDialogState();
}

class _OwnPinDialogState extends ConsumerState<OwnPinDialog> {
  final _pin = TextEditingController();
  String? _error;
  bool _checking = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _enter() async {
    final user = ref.read(userSessionProvider).current;
    if (_checking || user == null) return;
    final l10n = AppLocalizations.of(context);
    final pin = _pin.text;
    if (!isValidPin(pin)) {
      setState(() => _error = l10n.pinInvalid);
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _checking = true;
      _error = null;
    });
    final result =
        await container.read(userRepositoryProvider).verifyPin(user.id!, pin);
    if (!mounted) return;
    switch (result) {
      case PinCorrect():
        // (Signed out meanwhile: nothing was confirmed.)
        final same = container.read(userSessionProvider).currentId == user.id;
        if (same) container.read(userSessionProvider.notifier).ownPinEntered();
        Navigator.of(context).pop(same);
      case PinWrong(:final attemptsLeft):
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinWrong(attemptsLeft);
        });
      case PinLocked(:final remaining):
        _pin.clear();
        setState(() {
          _checking = false;
          _error = l10n.pinLocked(formatLockTime(remaining));
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final name =
        ref.watch(userSessionProvider.select((s) => s.current?.name)) ?? '';
    return AlertDialog(
      key: const ValueKey('own-pin-dialog'),
      scrollable: true,
      title: Text(l10n.fixOwnPinTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.fixOwnPinText),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('own-pin-field'),
            controller: _pin,
            autofocus: true,
            enabled: !_checking,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            textDirection: TextDirection.ltr,
            maxLength: pinMaxLength,
            inputFormatters: [_pinDigits],
            onSubmitted: (_) => _enter(),
            decoration: InputDecoration(
              labelText: l10n.userLoginPin(name),
              errorText: _error,
              errorMaxLines: 3,
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('own-pin-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('own-pin-ok'),
          onPressed: _checking ? null : _enter,
          child: Text(l10n.pinConfirmAction),
        ),
      ],
    );
  }
}
