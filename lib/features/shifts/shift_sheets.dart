import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/shift_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart';
import '../security/pin_dialogs.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'shift_providers.dart';

String _label(Currency currency) =>
    currency.symbol.isEmpty ? currency.code : currency.symbol;

// (The keyboard: inside the scroll view upright, outside it on a phone held
// sideways — see [SheetScrollView].)
EdgeInsets _sheetPadding(BuildContext context) => EdgeInsets.fromLTRB(
      16,
      0,
      16,
      16 + SheetScrollView.keyboard(context),
    );

// ---- Opening a shift --------------------------------------------------------

/// OPENS A SHIFT for whoever is signed in: the permission first (a user who
/// may not can ask a manager), then the sheet with the opening cash per
/// currency. Returns the open shift, or null when nothing was opened.
///
/// [announce] says "Shift opened" in a snack bar. NOT on the sale screen: a
/// snack bar lies over Save for four seconds, and with a shift open nothing
/// may stand on the way to Save — there the banner going is the answer.
Future<Shift?> openShiftFlow(
  BuildContext context, {
  bool announce = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!await authorize(context, Permission.shifts)) return null;
  final List<Currency> currencies;
  try {
    currencies = await container.read(shiftCurrenciesProvider.future);
  } on Object {
    return null;
  }
  if (!context.mounted) return null;
  final shift = await showModalBottomSheet<Shift>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => OpenShiftSheet(currencies: currencies),
  );
  if (shift != null && announce) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.shiftOpened)));
  }
  return shift;
}

/// The opening cash, one field per currency the drawer can hold. An empty
/// field is a drawer with none of that currency.
///
/// Pops the [Shift] it opened.
class OpenShiftSheet extends ConsumerStatefulWidget {
  const OpenShiftSheet({super.key, required this.currencies});

  /// The base currency first.
  final List<Currency> currencies;

  @override
  ConsumerState<OpenShiftSheet> createState() => _OpenShiftSheetState();
}

class _OpenShiftSheetState extends ConsumerState<OpenShiftSheet> {
  // Owned by this sheet for its whole life.
  late final Map<String, TextEditingController> _amounts = {
    for (final currency in widget.currencies)
      currency.code: TextEditingController(),
  };
  final Map<String, String> _errors = {};
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final controller in _amounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _open() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final opening = <String, int>{};
    final errors = <String, String>{};
    for (final currency in widget.currencies) {
      final text = _amounts[currency.code]!.text.trim();
      if (text.isEmpty) continue;
      final minor = parseAmountMinor(text, decimals: currency.decimalPlaces);
      if (minor == null || minor < 0) {
        errors[currency.code] = l10n.amountInvalid;
      } else {
        opening[currency.code] = minor;
      }
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _error = null;
    });
    if (errors.isNotEmpty) return;

    // Taken before the first await: the sheet may be gone when it ends.
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    // A shift; false = one is open already; null = the write failed.
    final result = await runSave<Object>(context, what: 'open shift', () async {
      try {
        return await container
            .read(shiftRepositoryProvider)
            .open(openingMinor: opening);
      } on ShiftAlreadyOpenException {
        return false;
      }
    });
    refreshShiftData(container);
    if (result is Shift) {
      // At work again: remembered until this shift is closed (app 1.4.6).
      unawaited(container.read(userSessionProvider.notifier).remember(true));
      if (navigator.mounted) navigator.pop(result);
      return;
    }
    if (mounted) {
      setState(() {
        _saving = false;
        if (result == false) _error = l10n.shiftAlreadyOpen;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final single = widget.currencies.length == 1;
    return SheetScrollView(
      key: const ValueKey('open-shift-sheet'),
      padding: _sheetPadding(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.shiftOpenTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(l10n.shiftOpeningHint, style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          for (final (index, currency) in widget.currencies.indexed) ...[
            AmountField(
              key: ValueKey('open-shift-amount-${currency.code}'),
              controller: _amounts[currency.code]!,
              label: single
                  ? l10n.shiftOpeningCash
                  : l10n.shiftOpeningCashIn(currency.code),
              currencyLabel: _label(currency),
              errorText: _errors[currency.code],
              autofocus: index == 0,
              enabled: !_saving,
              textInputAction: index == widget.currencies.length - 1
                  ? TextInputAction.done
                  : TextInputAction.next,
              onChanged: (_) {
                if (_errors.remove(currency.code) != null) setState(() {});
              },
            ),
            const SizedBox(height: 12),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                key: const ValueKey('open-shift-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          FilledButton(
            key: const ValueKey('open-shift-save'),
            onPressed: _saving ? null : _open,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.shiftOpenAction),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Cash in, cash out, adjustments ----------------------------------------

/// CASH IN / CASH OUT of the open [shift], or an ADJUSTMENT of the closed
/// one: who may is asked first —
///
/// - in a shop with users, the permission (`cashInOut`, or `manageShifts`
///   for an adjustment); a user without it can ask a manager, whose id then
///   stays on the entry;
/// - in a shop without users, the shop's PIN when one is set.
///
/// Then the sheet: amount, currency, reason. Returns true when an entry was
/// written.
Future<bool> cashMovementFlow(
  BuildContext context, {
  required Shift shift,
  required CashMovementKind kind,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final adjustment = kind == CashMovementKind.adjustment;
  final permission =
      adjustment ? Permission.manageShifts : Permission.cashInOut;
  final title = switch (kind) {
    CashMovementKind.cashIn => l10n.shiftCashIn,
    CashMovementKind.cashOut => l10n.shiftCashOut,
    CashMovementKind.adjustment => l10n.shiftAdjustTitle,
  };

  int? approvedBy;
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(context, permission);
    if (approval == null) return false;
    approvedBy = approval.approvedByUserId;
  } else if (!await requirePinIfSet(
    context,
    reason: title,
    // (Names what it is, so that a counter of a shop without users moves
    // cash without the owner's PIN — app 1.4.5.)
    permission: permission,
  )) {
    return false;
  }

  // An adjustment corrects a currency the shift was counted in; cash moves
  // in any currency the drawer can hold.
  final table = container.read(shiftCurrencyTableProvider);
  final List<Currency> currencies;
  try {
    final active = await container.read(shiftCurrenciesProvider.future);
    currencies = adjustment
        ? [
            for (final line in shift.cash)
              table[line.currencyCode] ??
                  active.firstWhere(
                    (c) => c.code == line.currencyCode,
                    orElse: () => Currency(
                      code: line.currencyCode,
                      nameAr: line.currencyCode,
                      nameEn: line.currencyCode,
                      decimalPlaces: 0,
                      rate: active.first.rate,
                    ),
                  ),
          ]
        : active;
  } on Object {
    return false;
  }
  if (currencies.isEmpty || !context.mounted) return false;

  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CashMovementSheet(
      shiftId: shift.id,
      kind: kind,
      currencies: currencies,
      approvedByUserId: approvedBy,
    ),
  );
  if (saved == true) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(switch (kind) {
            CashMovementKind.cashIn => l10n.shiftCashInSaved,
            CashMovementKind.cashOut => l10n.shiftCashOutSaved,
            CashMovementKind.adjustment => l10n.shiftAdjustSaved,
          }),
        ),
      );
  }
  return saved == true;
}

/// Amount, currency and reason of a cash movement. For an adjustment the
/// seller says which way it goes — more cash than was counted, or less —
/// instead of typing a sign.
///
/// Pops true when the entry was written.
class CashMovementSheet extends ConsumerStatefulWidget {
  const CashMovementSheet({
    super.key,
    required this.shiftId,
    required this.kind,
    required this.currencies,
    this.approvedByUserId,
  });

  final int shiftId;
  final CashMovementKind kind;

  /// The currencies offered; the first is selected.
  final List<Currency> currencies;

  /// The manager who allowed it ("Ask a manager").
  final int? approvedByUserId;

  @override
  ConsumerState<CashMovementSheet> createState() => _CashMovementSheetState();
}

class _CashMovementSheetState extends ConsumerState<CashMovementSheet> {
  // Owned by this sheet for its whole life.
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  late String _currencyCode = widget.currencies.first.code;
  bool _more = true;
  String? _amountError;
  String? _reasonError;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Currency get _currency => widget.currencies.firstWhere(
        (c) => c.code == _currencyCode,
        orElse: () => widget.currencies.first,
      );

  Future<void> _save() async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final currency = _currency;
    final amount =
        AmountField.parseAmount(_amount.text, decimals: currency.decimalPlaces);
    final reason = _reason.text.trim();
    setState(() {
      _amountError = amount == null ? l10n.amountInvalid : null;
      _reasonError = reason.isEmpty ? l10n.shiftReasonRequired : null;
    });
    if (amount == null || reason.isEmpty) return;

    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(shiftRepositoryProvider);
    setState(() => _saving = true);
    final saved = await runSave<bool>(context, what: 'cash movement', () async {
      switch (widget.kind) {
        case CashMovementKind.cashIn:
          await repository.cashIn(
            shiftId: widget.shiftId,
            amountMinor: amount,
            currencyCode: currency.code,
            reason: reason,
            approvedByUserId: widget.approvedByUserId,
          );
        case CashMovementKind.cashOut:
          await repository.cashOut(
            shiftId: widget.shiftId,
            amountMinor: amount,
            currencyCode: currency.code,
            reason: reason,
            approvedByUserId: widget.approvedByUserId,
          );
        case CashMovementKind.adjustment:
          await repository.adjust(
            shiftId: widget.shiftId,
            amountMinor: _more ? amount : -amount,
            currencyCode: currency.code,
            reason: reason,
            approvedByUserId: widget.approvedByUserId,
          );
      }
      return true;
    });
    if (saved == true) {
      // The sale screen's "no shift" answer is not about this: only the
      // figures are read again.
      container
        ..invalidate(currentShiftProvider)
        ..read(shiftRevisionProvider.notifier).bump();
      if (navigator.mounted) navigator.pop(true);
      return;
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final currency = _currency;
    final adjustment = widget.kind == CashMovementKind.adjustment;
    final title = switch (widget.kind) {
      CashMovementKind.cashIn => l10n.shiftCashIn,
      CashMovementKind.cashOut => l10n.shiftCashOut,
      CashMovementKind.adjustment => l10n.shiftAdjustTitle,
    };
    return SheetScrollView(
      key: const ValueKey('cash-move-sheet'),
      padding: _sheetPadding(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          if (adjustment) ...[
            // Two full-width choices, one under the other: their words are
            // long in every language.
            RadioGroup<bool>(
              groupValue: _more,
              onChanged: (value) {
                if (!_saving) setState(() => _more = value ?? true);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (more, label) in [
                    (true, l10n.shiftAdjustMore),
                    (false, l10n.shiftAdjustLess),
                  ])
                    RadioListTile<bool>(
                      key: ValueKey('cash-move-${more ? 'more' : 'less'}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: more,
                      title: Text(label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          AmountField(
            key: const ValueKey('cash-move-amount'),
            controller: _amount,
            label: l10n.amountLabel,
            currencyLabel: _label(currency),
            errorText: _amountError,
            autofocus: true,
            enabled: !_saving,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_amountError != null) setState(() => _amountError = null);
            },
          ),
          if (widget.currencies.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in widget.currencies)
                  ChoiceChip(
                    key: ValueKey('cash-move-currency-${c.code}'),
                    label: Text(c.code),
                    selected: c.code == currency.code,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() {
                              _currencyCode = c.code;
                              _amountError = null;
                            }),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('cash-move-reason'),
            controller: _reason,
            enabled: !_saving,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              if (_reasonError != null) setState(() => _reasonError = null);
            },
            decoration: InputDecoration(
              labelText: l10n.reasonLabel,
              errorText: _reasonError,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('cash-move-save'),
            onPressed: _saving ? null : _save,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}
