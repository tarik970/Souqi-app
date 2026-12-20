import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_text.dart';
import '../debts/debt_widgets.dart';
import '../sale/sale_providers.dart';
import 'purchase_providers.dart';

/// What is typed for a payment to a supplier: how much of the debt it pays,
/// and — when the money is in another currency — what is handed over. Owned
/// (and disposed) by the page around [SupplierPaymentFields].
class PaymentInput {
  PaymentInput({PurchasePayment? from, int decimals = 0, int paidDecimals = 0})
      : method = from?.method ?? PaymentMethod.cash,
        fromDrawer = from?.fromDrawer ?? true,
        paidCurrencyCode = from?.paidCurrencyCode,
        _paidTyped = from?.paidMinor != null {
    if (from != null) {
      amount.text = minorToInputText(from.amountMinor, decimals: decimals);
      if (from.paidMinor case final paidMinor?) {
        paid.text = minorToInputText(paidMinor, decimals: paidDecimals);
      }
    }
  }

  final amount = TextEditingController();
  final paid = TextEditingController();
  PaymentMethod method;
  bool fromDrawer;

  /// Null = the money is in the currency of the debt.
  String? paidCurrencyCode;

  /// [paid] was typed by hand: the rate does not write over it any more.
  bool _paidTyped;

  void dispose() {
    amount.dispose();
    paid.dispose();
  }

  /// The amount of the debt that is paid; null = not an amount.
  int? amountMinor(AnyMoney money, String currencyCode) => parseAmountMinor(
        amount.text,
        decimals: money.decimals(currencyCode),
      );

  /// What is handed over, in [paidCurrencyCode]; null = no other currency,
  /// or not an amount.
  int? paidMinor(AnyMoney money) => paidCurrencyCode == null
      ? null
      : AmountField.parseAmount(
          paid.text,
          decimals: money.decimals(paidCurrencyCode!),
        );

  /// The payment as it is typed, [amountMinor] of it already read; null when
  /// what is handed over cannot be read.
  PurchasePayment? payment(AnyMoney money, int amountMinor) {
    final paidMinor = this.paidMinor(money);
    if (paidCurrencyCode != null && paidMinor == null) return null;
    return PurchasePayment(
      amountMinor: amountMinor,
      method: method,
      fromDrawer: fromDrawer && method == PaymentMethod.cash,
      paidMinor: paidMinor,
      paidCurrencyCode: paidCurrencyCode,
    );
  }
}

/// THE FIELDS OF A PAYMENT TO A SUPPLIER — the page "Pay a supplier" and
/// "Paid now" on a delivery: the amount ([amountFixedMinor] for a cash
/// purchase, which is paid in full), the money it is paid with, how, and
/// whether it comes out of the drawer.
class SupplierPaymentFields extends ConsumerWidget {
  const SupplierPaymentFields({
    super.key,
    required this.input,
    required this.currencyCode,
    required this.onChanged,
    this.label,
    this.amountFixedMinor,
    this.allMinor,
    this.allLabel,
    this.amountError,
    this.paidError,
    this.autofocus = false,
  });

  final PaymentInput input;

  /// The currency of the debt.
  final String currencyCode;
  final VoidCallback onChanged;
  final String? label;

  /// Nothing to type: this is what is paid.
  final int? amountFixedMinor;

  /// "All of it", with this amount; null = not offered.
  final int? allMinor;
  final String Function(String amount)? allLabel;
  final String? amountError;
  final String? paidError;
  final bool autofocus;

  /// What is handed over follows the amount at today's rate, until somebody
  /// types it.
  void _follow(WidgetRef ref, AnyMoney money) {
    final code = input.paidCurrencyCode;
    if (code == null || input._paidTyped) return;
    final amount =
        amountFixedMinor ?? input.amountMinor(money, currencyCode);
    final worth = amount == null
        ? null
        : ref
            .read(currencyBookProvider)
            .value
            ?.convert(amount, from: currencyCode, to: code);
    input.paid.text = worth == null
        ? ''
        : minorToInputText(worth, decimals: money.decimals(code));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    // (Kept alive for [_follow].)
    ref.watch(currencyBookProvider);
    final others = [
      for (final currency in ref.watch(sellableCurrenciesProvider))
        if (currency.code != currencyCode) currency.code,
    ];
    final paidCode = input.paidCurrencyCode;
    final all = allMinor;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (amountFixedMinor case final fixed?)
          Text(
            l10n.purPaidInFull(money(fixed, currencyCode)),
            key: const ValueKey('supplier-paid-in-full'),
            style: theme.textTheme.titleMedium,
          )
        else
          AmountField(
            key: const ValueKey('supplier-payment-amount'),
            controller: input.amount,
            label: label ?? l10n.amountLabel,
            currencyLabel: money.label(currencyCode),
            errorText: amountError,
            autofocus: autofocus,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              _follow(ref, money);
              onChanged();
            },
          ),
        if (all != null && all > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('supplier-payment-all'),
              onPressed: () {
                input.amount.text = minorToInputText(
                  all,
                  decimals: money.decimals(currencyCode),
                );
                _follow(ref, money);
                onChanged();
              },
              icon: const Icon(Icons.done_all, size: 18),
              label: Text(
                (allLabel ?? l10n.purPayAll)(money(all, currencyCode)),
                textAlign: TextAlign.start,
              ),
            ),
          ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(l10n.purPaidWith, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final code in [currencyCode, ...others])
                ChoiceChip(
                  key: ValueKey('supplier-paid-with-$code'),
                  label: Text(code),
                  selected: (paidCode ?? currencyCode) == code,
                  onSelected: (_) {
                    input
                      ..paidCurrencyCode = code == currencyCode ? null : code
                      .._paidTyped = false
                      ..paid.text = '';
                    _follow(ref, money);
                    onChanged();
                  },
                ),
            ],
          ),
        ],
        if (paidCode != null) ...[
          const SizedBox(height: 12),
          AmountField(
            key: const ValueKey('supplier-paid-amount'),
            controller: input.paid,
            label: l10n.purHandedOver,
            currencyLabel: money.label(paidCode),
            errorText: paidError,
            textInputAction: TextInputAction.done,
            onChanged: (text) {
              input._paidTyped = text.trim().isNotEmpty;
              onChanged();
            },
          ),
        ],
        const SizedBox(height: 12),
        Text(l10n.paymentMethodLabel, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final method in PaymentMethod.values)
              ChoiceChip(
                key: ValueKey('supplier-method-${method.name}'),
                label: Text(paymentMethodLabel(l10n, method)),
                selected: input.method == method,
                onSelected: (_) {
                  input.method = method;
                  onChanged();
                },
              ),
          ],
        ),
        // Only where somebody counts a drawer.
        if (featureOn(Feature.shifts) && input.method == PaymentMethod.cash)
          SwitchListTile(
            key: const ValueKey('supplier-from-drawer'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.purFromDrawer),
            subtitle: Text(l10n.purFromDrawerHint),
            value: input.fromDrawer,
            onChanged: (on) {
              input.fromDrawer = on;
              onChanged();
            },
          ),
      ],
    );
  }
}
