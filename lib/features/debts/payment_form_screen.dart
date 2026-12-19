import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/money/exchange.dart';
import '../../core/money/money_format.dart';
import '../../core/licensing/license_status.dart';
import '../../core/providers.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../sale/credit_offline.dart';
import '../sale/sale_providers.dart';
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import 'debt_providers.dart';
import 'debt_text.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import 'debt_widgets.dart';
import 'receipt_screen.dart';

/// Records a payment from a customer: amount (with a "pay full balance"
/// shortcut), currency — converted to the base currency with the rate shown,
/// which can be changed for this payment and is stored with it — method and
/// note. Saving opens the receipt ("سند قبض"), ready to print or send.
///
/// MORE THAN THE CUSTOMER OWES (app 1.4.6) is never taken in silence: the
/// form says "The customer owes only X" and asks ([OverpaymentDialog]); the
/// extra is the customer's credit, on the receipt too. A counter that is
/// connected asks the MAIN DEVICE what the customer owes at that moment
/// (`ClientRuntime.askPayment`) — another device may have taken the money
/// a second ago; one that is not says "Balance as of …" and goes by its own
/// books, and the main device's review list hears of an overpayment.
///
/// Reached from the customer's Account tab and from the debtors list.
class RecordPaymentScreen extends ConsumerStatefulWidget {
  const RecordPaymentScreen({super.key, required this.customerId});

  final int customerId;

  @override
  ConsumerState<RecordPaymentScreen> createState() =>
      _RecordPaymentScreenState();
}

class _RecordPaymentScreenState extends ConsumerState<RecordPaymentScreen> {
  // Owned by this page for its whole life.
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _note = TextEditingController();

  /// Null = the base currency.
  String? _currencyCode;
  PaymentMethod _method = PaymentMethod.cash;
  String? _amountError;
  String? _rateError;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _rate.dispose();
    _note.dispose();
    super.dispose();
  }

  void _selectCurrency(Currency currency, Currency base) {
    setState(() {
      _currencyCode = currency.code == base.code ? null : currency.code;
      _rate.text =
          currency.code == base.code ? '' : rateToInputText(currency.rate);
      _amountError = null;
      _rateError = null;
    });
  }

  /// The rate typed for this payment, or null when it is not a rate.
  RateFraction? _typedRate() {
    try {
      return parseRateFraction(_rate.text);
    } on FormatException {
      return null;
    }
  }

  /// What the typed amount is worth in base minor units; null while the
  /// amount or the rate cannot be read.
  int? _baseValue(Currency currency, Currency base) {
    final amount =
        AmountField.parseAmount(_amount.text, decimals: currency.decimalPlaces);
    if (amount == null) return null;
    if (currency.code == base.code) return amount;
    final rate = _typedRate();
    if (rate == null) return null;
    return toBaseMinor(
      amountMinor: amount,
      fromDecimals: currency.decimalPlaces,
      fromRate: rate,
      baseDecimals: base.decimalPlaces,
    );
  }

  Future<void> _save(Currency currency, Currency base) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final amount =
        AmountField.parseAmount(_amount.text, decimals: currency.decimalPlaces);
    final foreign = currency.code != base.code;
    final rate = foreign ? _typedRate() : RateFraction.one;
    final value = _baseValue(currency, base);
    setState(() {
      _amountError = amount == null || (value != null && value <= 0)
          ? l10n.amountInvalid
          : null;
      _rateError = rate == null ? l10n.invalidNumber : null;
    });
    if (amount == null || rate == null || value == null || value <= 0) return;

    // Taken before the first await: a payment the user confirmed is recorded
    // and shown everywhere even if this page is closed meanwhile.
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    // PERMISSIONS (app 1.4.5): taking a payment is a permission of its own
    // — the debts can be open to somebody who only looks. Nothing is asked
    // of a user who may, nor in a shop without users.
    if (!await authorize(context, Permission.debtPayments)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final debts = container.read(debtRepositoryProvider);
    final method = _method;
    final note = _note.text;
    final client =
        DeviceGate.isClient ? container.read(clientRuntimeProvider) : null;
    String? uuid;
    int? owes;
    var sure = false;
    if (client != null && client.isConnected) {
      uuid = await debts.customerUuid(widget.customerId);
      if (uuid != null) owes = await client.askPayment(uuid, value);
      if (owes != null && value > (owes > 0 ? owes : 0)) {
        if (!mounted) return;
        if (!await _moreThanOwed(owes, value)) {
          if (mounted) setState(() => _saving = false);
          return;
        }
        sure = true;
        // Said yes: the main device counts it for whoever asks next.
        owes = await client.askPayment(uuid!, value, sure: true) ?? owes;
      }
    }
    // (Looked at inside the write: the balance may change in between.)
    OverpaymentException? over;
    Future<DebtEntry?> record() async {
      over = null;
      // (The page cannot be left while it saves: `PopScope`.)
      if (!mounted) return null;
      final result = await runSave<Object>(
        context,
        what: 'payment',
        () async {
          try {
            return await debts.recordPayment(
              customerId: widget.customerId,
              amountMinor: amount,
              currencyCode: currency.code,
              currencyDecimals: currency.decimalPlaces,
              rate: rate,
              baseCode: base.code,
              baseDecimals: base.decimalPlaces,
              method: method,
              note: note,
              refuseOverpayment: !sure,
              owesBaseMinor: owes,
            );
          } on OverpaymentException catch (refused) {
            return refused;
          }
        },
      );
      if (result is OverpaymentException) over = result;
      return result is DebtEntry ? result : null;
    }

    var entry = await record();
    if (over case final refused? when entry == null && mounted) {
      if (await _moreThanOwed(
        refused.owesBaseMinor,
        refused.amountBaseMinor,
      )) {
        sure = true;
        entry = await record();
      }
    }
    if (entry == null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    // The main device — and through it every other one — hears of it now.
    client?.pushNow();
    final entryId = entry.id;
    refreshDebtData(container);
    if (!navigator.mounted) return;
    navigator.pushReplacement(MaterialPageRoute<void>(
      builder: (_) => ReceiptScreen(entryId: entryId),
    ));
  }

  /// "The customer owes only X": whether the payment is saved all the same.
  Future<bool> _moreThanOwed(int owes, int value) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => ClosesWithDebtSession(
          child: OverpaymentDialog(
            owesBaseMinor: owes,
            paidBaseMinor: value,
            money: ref.read(baseMoneyProvider).call,
          ),
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(baseMoneyProvider);
    final customer = ref.watch(customerProvider(widget.customerId)).value;
    final summary = ref.watch(accountSummaryProvider(widget.customerId)).value;
    final base = ref.watch(baseCurrencyProvider).value;
    final sellable = ref.watch(sellableCurrenciesProvider);
    final locale = ref.watch(appLocaleProvider).languageCode;

    if (base == null) {
      return Scaffold(appBar: AppBar(title: Text(l10n.recordPayment)));
    }
    final currencies = [
      base,
      for (final c in sellable)
        if (c.code != base.code) c,
    ];
    final currency = currencies.firstWhere(
      (c) => c.code == _currencyCode,
      orElse: () => base,
    );
    final foreign = currency.code != base.code;
    final value = _baseValue(currency, base);
    final balance = summary?.balanceBaseMinor;
    String label(Currency c) => c.symbol.isEmpty ? c.code : c.symbol;

    // Without a license the ledger is read-only: no new payment.
    if (!ref.watch(licenseProvider).canRecordDebt) {
      return LicenseLockedScaffold(
        title: l10n.recordPayment,
        action: LicensedAction.recordDebt,
      );
    }
    // Nor on a client that has not met the main device for too long.
    final absent = hubAbsentScreen(ref, l10n.recordPayment);
    if (absent != null) return absent;

    return PopScope(
      // What is being saved is finished first: seconds at most.
      canPop: !_saving,
      child: Scaffold(
      appBar: AppBar(title: Text(l10n.recordPayment)),
      body: DebtLockGate(
        child: ListView(
        key: const ValueKey('payment-form'),
        padding: const EdgeInsets.all(16),
        children: [
          if (customer != null)
            Text(customer.name, style: theme.textTheme.titleLarge),
          if (balance != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: BalanceText(balance, key: const ValueKey('payment-balance')),
            ),
          // A counter that is not connected: how old that balance is.
          CreditOfflineLine(
            offline:
                ref.watch(creditOfflineProvider).value ?? CreditOffline.none,
          ),
          const SizedBox(height: 16),
          AmountField(
            key: const ValueKey('payment-amount'),
            controller: _amount,
            label: l10n.amountLabel,
            currencyLabel: label(currency),
            errorText: _amountError,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _amountError = null),
          ),
          if (balance != null && balance > 0)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('payment-full-balance'),
                onPressed: () => setState(() {
                  // The balance is in the base currency, so is the shortcut.
                  _currencyCode = null;
                  _rate.text = '';
                  _amount.text =
                      minorToInputText(balance, decimals: base.decimalPlaces);
                  _amountError = null;
                }),
                icon: const Icon(Icons.done_all, size: 18),
                label: Text(
                  '${l10n.payFullBalance} (${money(balance)})',
                  textAlign: TextAlign.start,
                ),
              ),
            ),
          if (currencies.length > 1) ...[
            const SizedBox(height: 8),
            Text(l10n.paymentCurrencyLabel, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in currencies)
                  ChoiceChip(
                    key: ValueKey('payment-currency-${c.code}'),
                    label: Text(c.code),
                    selected: c.code == currency.code,
                    onSelected: (_) => _selectCurrency(c, base),
                  ),
              ],
            ),
          ],
          if (foreign) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('payment-rate'),
              controller: _rate,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              onChanged: (_) => setState(() => _rateError = null),
              decoration: InputDecoration(
                labelText:
                    l10n.paymentRateLabel(label(base), currency.code),
                errorText: _rateError,
                border: const OutlineInputBorder(),
              ),
            ),
            if (value != null && value > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  l10n.paymentCountsAs(money(value)),
                  key: const ValueKey('payment-base-value'),
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.primary),
                ),
              ),
          ],
          if (value != null && balance != null && value > balance)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                // Whatever the balance was, what is left over is theirs.
                l10n.paymentOverBalance(money(value - balance)),
                key: const ValueKey('payment-over-balance'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.tertiary),
              ),
            ),
          const SizedBox(height: 16),
          Text(l10n.paymentMethodLabel, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final method in PaymentMethod.values)
                ChoiceChip(
                  key: ValueKey('payment-method-${method.name}'),
                  label: Text(paymentMethodLabel(l10n, method)),
                  selected: _method == method,
                  onSelected: (_) => setState(() => _method = method),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('payment-note'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: l10n.noteOptional,
              border: const OutlineInputBorder(),
            ),
          ),
          if (summary?.lastPaymentAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                l10n.lastPaymentOn(formatDay(summary!.lastPaymentAt!, locale)),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('payment-save'),
            onPressed: _saving ? null : () => _save(currency, base),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _saving && DeviceGate.isClient
                    ? l10n.fixPayChecking
                    : l10n.save,
              ),
            ),
          ),
        ],
        ),
      ),
      ),
    );
  }
}

/// A PAYMENT OF MORE THAN THE CUSTOMER OWES (app 1.4.6): "The customer owes
/// only 4,000. This payment is 10,000. The extra 6,000 becomes the
/// customer's credit." Pops true when the cashier saves it all the same.
class OverpaymentDialog extends StatelessWidget {
  const OverpaymentDialog({
    super.key,
    required this.owesBaseMinor,
    required this.paidBaseMinor,
    required this.money,
  });

  /// What the customer owes right now; negative = the shop owes them.
  final int owesBaseMinor;
  final int paidBaseMinor;
  final String Function(int minor) money;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final owes = owesBaseMinor > 0 ? owesBaseMinor : 0;
    return AlertDialog(
      key: const ValueKey('payment-over-dialog'),
      scrollable: true,
      icon: Icon(Icons.error_outline, color: theme.colorScheme.error),
      title: Text(l10n.fixPayOverTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            owesBaseMinor > 0
                ? l10n.fixPayOwesOnly(money(owesBaseMinor))
                : owesBaseMinor < 0
                    ? l10n.fixPayHasCredit(money(-owesBaseMinor))
                    : l10n.fixPayOwesNothing,
            key: const ValueKey('payment-over-owes'),
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.fixPayExtraCredit(
              money(paidBaseMinor),
              money(paidBaseMinor - owes),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('payment-over-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('payment-over-save'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.fixPaySaveCredit),
        ),
      ],
    );
  }
}
