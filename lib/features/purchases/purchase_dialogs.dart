import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart';
import '../sale/sale_providers.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';

/// The dialogs of purchases and suppliers (app 2.0.1). Each owns its fields
/// and pops what was typed; writing is the screen's.

/// What was typed in a [SupplierBalanceDialog].
class BalanceChoice {
  const BalanceChoice({
    required this.signedMinor,
    required this.currencyCode,
    this.reason = '',
    this.dueAt,
  });

  /// More than 0: the shop owes (more).
  final int signedMinor;
  final String currencyCode;
  final String reason;
  final DateTime? dueAt;
}

/// The OPENING BALANCE of a supplier, or — with a reason — a correction of
/// the balance. Pops a [BalanceChoice].
class SupplierBalanceDialog extends ConsumerStatefulWidget {
  const SupplierBalanceDialog({
    super.key,
    required this.supplier,
    required this.opening,
  });

  final Supplier supplier;
  final bool opening;

  @override
  ConsumerState<SupplierBalanceDialog> createState() =>
      _SupplierBalanceDialogState();
}

class _SupplierBalanceDialogState extends ConsumerState<SupplierBalanceDialog> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  late String? _currency = widget.supplier.currencyCode;
  bool _weOwe = true;
  DateTime? _due;
  String? _amountError;
  String? _reasonError;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _save(String code) {
    final l10n = AppLocalizations.of(context);
    final amount = AmountField.parseAmount(
      _amount.text,
      decimals: ref.read(anyMoneyProvider).decimals(code),
    );
    final reason = _reason.text.trim();
    setState(() {
      _amountError = amount == null ? l10n.amountInvalid : null;
      _reasonError =
          !widget.opening && reason.isEmpty ? l10n.reasonRequired : null;
    });
    if (amount == null || _reasonError != null) return;
    Navigator.of(context).pop(
      BalanceChoice(
        signedMinor: _weOwe ? amount : -amount,
        currencyCode: code,
        reason: reason,
        dueAt: widget.opening && _weOwe ? _due : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final money = ref.watch(anyMoneyProvider);
    final currencies = [
      for (final currency in ref.watch(sellableCurrenciesProvider))
        currency.code,
    ];
    final code = currencies.contains(_currency)
        ? _currency!
        : (currencies.firstOrNull ?? '');
    return AlertDialog(
      key: const ValueKey('supplier-balance-dialog'),
      scrollable: true,
      title: Text(widget.opening ? l10n.openingBalance : l10n.purCorrectBalance),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(supplierName(l10n, widget.supplier)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('balance-we-owe'),
                label: Text(
                  widget.opening ? l10n.purOweThem : l10n.purOweMore,
                ),
                selected: _weOwe,
                onSelected: (_) => setState(() => _weOwe = true),
              ),
              ChoiceChip(
                key: const ValueKey('balance-they-owe'),
                label: Text(
                  widget.opening ? l10n.purOweUs : l10n.purOweLess,
                ),
                selected: !_weOwe,
                onSelected: (_) => setState(() => _weOwe = false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AmountField(
            key: const ValueKey('balance-amount'),
            controller: _amount,
            label: l10n.amountLabel,
            currencyLabel: money.label(code),
            errorText: _amountError,
            autofocus: true,
            onChanged: (_) {
              if (_amountError != null) setState(() => _amountError = null);
            },
          ),
          if (currencies.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final currency in currencies)
                  ChoiceChip(
                    key: ValueKey('balance-currency-$currency'),
                    label: Text(currency),
                    selected: currency == code,
                    onSelected: (_) => setState(() => _currency = currency),
                  ),
              ],
            ),
          ],
          if (widget.opening && _weOwe) ...[
            const SizedBox(height: 12),
            DateRow(
              key: const ValueKey('balance-due'),
              label: l10n.dueDateLabel,
              value: _due,
              placeholder: l10n.purNoDate,
              onChanged: (day) => setState(() => _due = day),
              onCleared: () => setState(() => _due = null),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('balance-reason'),
            controller: _reason,
            maxLength: 200,
            onChanged: (_) {
              if (_reasonError != null) setState(() => _reasonError = null);
            },
            decoration: InputDecoration(
              labelText: widget.opening ? l10n.noteOptional : l10n.reasonLabel,
              errorText: _reasonError,
              counterText: '',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('balance-save'),
          onPressed: code.isEmpty ? null : () => _save(code),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// A PURCHASE THE MAIN DEVICE HAS ONLY A PART OF (app 2.0.4): the rest is on
/// [device]. Wait for it — or, when it never comes back, void the purchase
/// anyway (pops true; the PIN, the warning and the reason come after).
class PurchaseWaitingDialog extends StatelessWidget {
  const PurchaseWaitingDialog({
    super.key,
    required this.device,
    this.correct = false,
  });

  final String device;

  /// It was to be corrected, not voided (app 2.0.5).
  final bool correct;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('purchase-waiting-dialog'),
      scrollable: true,
      icon: const Icon(Icons.hourglass_bottom),
      title: Text(l10n.purAnywayTitle),
      content: Text(
        correct
            ? l10n.purAnywayTextCorrect(device)
            : l10n.purAnywayText(device),
      ),
      actions: [
        TextButton(
          key: ValueKey(
            correct ? 'purchase-correct-anyway' : 'purchase-void-anyway',
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            correct ? l10n.purAnywayCorrect : l10n.purAnywayDo,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
        FilledButton(
          key: const ValueKey('purchase-wait'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.purAnywayWait),
        ),
      ],
    );
  }
}

/// Why something is voided, cancelled or corrected, with what it does said
/// above. Pops the reason — required, unless [optional].
class PurchaseReasonDialog extends StatefulWidget {
  const PurchaseReasonDialog({
    super.key,
    required this.title,
    required this.message,
    required this.action,
    this.back,
    this.optional = false,
  });

  final String title;
  final String message;
  final String action;

  /// What the other button says instead of "Cancel" — where [action] itself
  /// cancels something.
  final String? back;
  final bool optional;

  @override
  State<PurchaseReasonDialog> createState() => _PurchaseReasonDialogState();
}

class _PurchaseReasonDialogState extends State<PurchaseReasonDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _reason.text.trim();
    if (text.isEmpty && !widget.optional) {
      setState(() => _error = AppLocalizations.of(context).reasonRequired);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('purchase-reason-dialog'),
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('purchase-reason'),
            controller: _reason,
            autofocus: true,
            maxLength: 200,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: l10n.reasonLabel,
              errorText: _error,
              counterText: '',
              border: const OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.back ?? l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('purchase-reason-ok'),
          onPressed: _submit,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// "Entered already?": the same number of the same supplier's paper. Pops
/// true = receive it all the same.
class SameDeliveryDialog extends StatelessWidget {
  const SameDeliveryDialog({
    super.key,
    required this.purchase,
    required this.day,
  });

  final Purchase purchase;

  /// When it came, as it is read.
  final String day;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('same-delivery-dialog'),
      scrollable: true,
      title: Text(l10n.purSameDeliveryTitle),
      content: Text(
        l10n.purSameDeliveryText(
          purchase.supplierDocNo ?? '',
          purchaseSupplierName(l10n, purchase),
          paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
          day,
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('same-delivery-back'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.purSameDeliveryBack),
        ),
        TextButton(
          key: const ValueKey('same-delivery-anyway'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.purSameDeliveryAnyway),
        ),
      ],
    );
  }
}

/// A price typed by hand (a selling price after a delivery). Pops minor
/// units, more than 0.
class PriceDialog extends StatefulWidget {
  const PriceDialog({
    super.key,
    required this.name,
    required this.label,
    required this.currencyLabel,
    required this.decimals,
    required this.priceMinor,
  });

  final String name;
  final String label;
  final String currencyLabel;
  final int decimals;
  final int priceMinor;

  @override
  State<PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<PriceDialog> {
  late final _price = TextEditingController(
    text: minorToInputText(widget.priceMinor, decimals: widget.decimals),
  );
  String? _error;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _save() {
    final price =
        AmountField.parseAmount(_price.text, decimals: widget.decimals);
    if (price == null) {
      setState(() => _error = AppLocalizations.of(context).amountInvalid);
      return;
    }
    Navigator.of(context).pop(price);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('price-dialog'),
      scrollable: true,
      title: Text(widget.name),
      content: AmountField(
        key: const ValueKey('price-dialog-price'),
        controller: _price,
        label: widget.label,
        currencyLabel: widget.currencyLabel,
        errorText: _error,
        autofocus: true,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('price-dialog-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
