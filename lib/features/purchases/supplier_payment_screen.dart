import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/licensing/license_status.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import '../sale/sale_providers.dart';
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_payment_fields.dart';

/// PAYS A SUPPLIER (app 2.0.1, docs/inventory-design.md §8.4): a part or all
/// of what is owed in one currency, with money of that or of another one —
/// both amounts are kept —, from the drawer or not. Saving opens the
/// receipt.
///
/// More than is owed is allowed, and said: it is then theirs to make good.
class SupplierPaymentScreen extends ConsumerStatefulWidget {
  const SupplierPaymentScreen({super.key, required this.supplierId});

  final int supplierId;

  @override
  ConsumerState<SupplierPaymentScreen> createState() =>
      _SupplierPaymentScreenState();
}

class _SupplierPaymentScreenState extends ConsumerState<SupplierPaymentScreen> {
  // Owned by this page for its whole life.
  final _input = PaymentInput();
  final _note = TextEditingController();

  /// The currency of the debt that is paid; null = the first one owed.
  String? _currencyCode;
  String? _amountError;
  String? _paidError;
  bool _saving = false;

  @override
  void dispose() {
    _input.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(String currencyCode) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final money = ref.read(anyMoneyProvider);
    final amount = _input.amountMinor(money, currencyCode);
    final payment =
        amount == null ? null : _input.payment(money, amount);
    setState(() {
      _amountError = amount == null || amount <= 0 ? l10n.amountInvalid : null;
      _paidError = amount != null && payment == null ? l10n.amountInvalid : null;
    });
    if (payment == null || amount! <= 0) return;

    // Taken before the first await: a payment that was confirmed is recorded
    // and shown even if this page is closed meanwhile.
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final client = container.read(clientRuntimeProvider);
    setState(() => _saving = true);
    final entry = await runSave<SupplierEntry>(
      context,
      what: 'supplier payment',
      () => container.read(supplierRepositoryProvider).pay(
            supplierId: widget.supplierId,
            amountMinor: amount,
            currencyCode: currencyCode,
            paidMinor: payment.paidMinor,
            paidCurrencyCode: payment.paidCurrencyCode,
            method: payment.method,
            fromDrawer: payment.fromDrawer,
            note: _note.text,
          ),
    );
    if (entry == null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    client?.pushNow();
    refreshAfterPurchase(container);
    if (!navigator.mounted) return;
    navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SupplierReceiptScreen(entryId: entry.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    if (!ref.watch(licenseProvider).canRecordDebt) {
      return LicenseLockedScaffold(
        title: l10n.purPay,
        action: LicensedAction.recordDebt,
      );
    }
    final absent = hubAbsentScreen(ref, l10n.purPay);
    if (absent != null) return absent;

    final supplier = ref.watch(supplierProvider(widget.supplierId)).value;
    final balances =
        ref.watch(supplierBalancesProvider(widget.supplierId)).value;
    if (supplier == null || balances == null) {
      return Scaffold(appBar: AppBar(title: Text(l10n.purPay)));
    }
    final owed = [
      for (final balance in balances)
        if (balance.minor > 0) balance,
    ];
    // What is owed first; then the other currencies, for a payment in
    // advance.
    final currencies = {
      for (final balance in owed) balance.currencyCode,
      ?supplier.currencyCode,
      for (final currency in ref.watch(sellableCurrenciesProvider))
        currency.code,
    }.toList();
    if (currencies.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(l10n.purPay)));
    }
    final code = currencies.contains(_currencyCode)
        ? _currencyCode!
        : currencies.first;
    final balance = balances
        .where((balance) => balance.currencyCode == code)
        .fold(0, (sum, balance) => sum + balance.minor);
    final typed = _input.amountMinor(money, code);

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.purPay)),
        body: ListView(
          key: const ValueKey('supplier-payment'),
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            Text(
              supplierName(l10n, supplier),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            if (balances.isEmpty) Text(l10n.purOweNothing),
            for (final balance in balances)
              Text(
                owedInWords(l10n, balance, money),
                style: theme.textTheme.titleMedium,
              ),
            if (currencies.length > 1) ...[
              const SizedBox(height: 12),
              Text(l10n.purPayWhichDebt, style: theme.textTheme.bodySmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final currency in currencies)
                    ChoiceChip(
                      key: ValueKey('supplier-debt-$currency'),
                      label: Text(currency),
                      selected: currency == code,
                      onSelected: (_) => setState(() {
                        _currencyCode = currency;
                        _input
                          ..amount.text = ''
                          ..paidCurrencyCode = null
                          ..paid.text = '';
                        _amountError = null;
                        _paidError = null;
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            SupplierPaymentFields(
              input: _input,
              currencyCode: code,
              allMinor: balance > 0 ? balance : null,
              amountError: _amountError,
              paidError: _paidError,
              autofocus: true,
              onChanged: () => setState(() {
                _amountError = null;
                _paidError = null;
              }),
            ),
            if (typed != null && typed > (balance > 0 ? balance : 0))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.purMoreThanOwed(
                    money(typed - (balance > 0 ? balance : 0), code),
                  ),
                  key: const ValueKey('supplier-payment-over'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.tertiary),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('supplier-payment-note'),
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.noteOptional,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              key: const ValueKey('supplier-payment-save'),
              onPressed: _saving ? null : () => _save(code),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(l10n.save),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
