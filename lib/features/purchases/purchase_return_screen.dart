import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/licensing/license_status.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/purchase_repository.dart';
import '../../domain/models/debt.dart' show PaymentMethod;
import '../../domain/models/pricing.dart' show baseQuantityThousandths;
import '../../domain/models/purchase.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_text.dart' show paymentMethodLabel;
import '../debts/debt_widgets.dart' show AmountField;
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import '../returns/correction_claim.dart';
import '../stock/stock_text.dart' show stockQty;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';

/// GOODS GO BACK TO THE SUPPLIER (app 2.0.1, docs/inventory-design.md §8.3):
/// how many of each line — in the unit they came in or one by one —, what
/// the supplier pays back at once, and why. The rest is owed less.
///
/// Opens on a purchase the main device already said yes to ([claim]); it is
/// let go when nothing is sent back after all.
class PurchaseReturnScreen extends ConsumerStatefulWidget {
  const PurchaseReturnScreen({
    super.key,
    required this.purchaseId,
    this.claim = InvoiceClaim.none,
  });

  final int purchaseId;
  final InvoiceClaim claim;

  @override
  ConsumerState<PurchaseReturnScreen> createState() =>
      _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends ConsumerState<PurchaseReturnScreen> {
  // Owned by this page for its whole life.
  final _qty = <int, TextEditingController>{};
  final _cash = TextEditingController();
  final _reason = TextEditingController();

  /// Lines that are counted one by one although they came in packages.
  final _byPiece = <int>{};
  bool _paidBack = false;
  bool _toDrawer = true;
  PaymentMethod _method = PaymentMethod.cash;
  String? _cashError;
  bool _saving = false;
  bool _saved = false;

  @override
  void dispose() {
    if (!_saved) unawaited(widget.claim.letGo());
    for (final controller in _qty.values) {
      controller.dispose();
    }
    _cash.dispose();
    _reason.dispose();
    super.dispose();
  }

  TextEditingController _fieldOf(PurchaseItem item) =>
      _qty.putIfAbsent(item.id, TextEditingController.new);

  bool _inPackages(PurchaseItem item) =>
      item.packageFactorThousandths != null && !_byPiece.contains(item.id);

  /// In base units, in thousandths; null = not a quantity, or more than is
  /// left.
  int? _read(PurchaseItem item) {
    final text = _fieldOf(item).text.trim();
    if (text.isEmpty) return 0;
    final typed = parseQuantityThousandths(text);
    if (typed == null || typed < 0) return null;
    final base = _inPackages(item)
        ? baseQuantityThousandths(typed, item.packageFactorThousandths!)
        : typed;
    return base > item.returnableThousandths ? null : base;
  }

  Future<void> _save(Purchase purchase, int total) async {
    if (_saving) return;
    final l10n = AppLocalizations.of(context);
    final money = ref.read(anyMoneyProvider);
    final quantities = {
      for (final item in purchase.items) item.id: _read(item) ?? 0,
    };
    var cash = 0;
    if (purchase.supplierIsCash) {
      cash = total;
    } else if (_paidBack && total > 0) {
      final typed = AmountField.parseAmount(
        _cash.text,
        decimals: money.decimals(purchase.currencyCode),
      );
      setState(() {
        _cashError = typed == null
            ? l10n.amountInvalid
            : typed > total
                ? l10n.purNoMoreThan(money(total, purchase.currencyCode))
                : null;
      });
      if (_cashError != null) return;
      cash = typed!;
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final client = container.read(clientRuntimeProvider);
    setState(() => _saving = true);
    final id = await runSave<int>(
      context,
      what: 'purchase return',
      () async {
        try {
          return await container.read(purchaseRepositoryProvider).returnGoods(
                widget.purchaseId,
                quantities,
                cashMinor: cash,
                method: _method,
                toDrawer: _toDrawer && _method == PaymentMethod.cash,
                reason: _reason.text,
              );
        } on PurchaseException catch (problem) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(purchaseProblemText(l10n, problem))),
            );
          return 0;
        }
      },
    );
    if (id == null || id == 0) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    _saved = true;
    client?.pushNow();
    refreshAfterPurchase(container);
    if (!navigator.mounted) return;
    unawaited(
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PurchaseReturnPaperScreen(returnId: id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (!ref.watch(licenseProvider).canRecordDebt) {
      return LicenseLockedScaffold(
        title: l10n.purReturnGoods,
        action: LicensedAction.recordDebt,
      );
    }
    final absent = hubAbsentScreen(ref, l10n.purReturnGoods);
    if (absent != null) return absent;
    final purchase = ref.watch(purchaseProvider(widget.purchaseId)).value;
    if (purchase == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.purReturnGoods)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final costs = ref.watch(seesCostsProvider);
    final code = purchase.currencyCode;
    final items = [
      for (final item in purchase.items)
        if (item.returnableThousandths > 0) item,
    ];
    final typed = {for (final item in items) item.id: _read(item)};
    final bad = typed.values.contains(null);
    final wanted = {
      for (final MapEntry(:key, :value) in typed.entries)
        if (value != null && value > 0) key: value,
    };
    final total = wanted.isEmpty
        ? 0
        : PurchaseRepository.returnLinesOf(purchase, wanted)
            .fold(0, (sum, line) => sum + (line.totalMinor ?? 0));

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.purReturnGoods)),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey('purchase-return-form'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Text(
                    [
                      purchaseSupplierName(l10n, purchase),
                      l10n.purNumber(
                        paperNo(l10n, purchase.seriesNo, purchase.seriesPrefix),
                      ),
                    ].join(' · '),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  for (final item in items)
                    _line(l10n, theme, item, locale, typed[item.id]),
                  if (items.isEmpty) Text(l10n.purNothingLeft),
                  if (costs && total > 0) ...[
                    const Divider(),
                    Text(
                      l10n.purReturnWorth(money(total, code)),
                      key: const ValueKey('return-total'),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (!purchase.supplierIsCash)
                      SwitchListTile(
                        key: const ValueKey('return-paid-back'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.purPaidBack),
                        subtitle: Text(l10n.purPaidBackHint),
                        value: _paidBack,
                        onChanged: (on) => setState(() {
                          _paidBack = on;
                          _cashError = null;
                          if (on && _cash.text.trim().isEmpty) {
                            _cash.text = minorToInputText(
                              total,
                              decimals: money.decimals(code),
                            );
                          }
                        }),
                      ),
                    if (_paidBack && !purchase.supplierIsCash) ...[
                      const SizedBox(height: 4),
                      AmountField(
                        key: const ValueKey('return-cash'),
                        controller: _cash,
                        label: l10n.amountLabel,
                        currencyLabel: money.label(code),
                        errorText: _cashError,
                        onChanged: (_) => setState(() => _cashError = null),
                      ),
                    ],
                  ],
                  if (total > 0 && (_paidBack || purchase.supplierIsCash)) ...[
                    const SizedBox(height: 12),
                    if (purchase.supplierIsCash)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(l10n.purCashGivesBack),
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final method in PaymentMethod.values)
                          ChoiceChip(
                            key: ValueKey('return-method-${method.name}'),
                            label: Text(paymentMethodLabel(l10n, method)),
                            selected: _method == method,
                            onSelected: (_) => setState(() => _method = method),
                          ),
                      ],
                    ),
                    if (featureOn(Feature.shifts) &&
                        _method == PaymentMethod.cash)
                      SwitchListTile(
                        key: const ValueKey('return-to-drawer'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n.purToDrawer),
                        value: _toDrawer,
                        onChanged: (on) => setState(() => _toDrawer = on),
                      ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('return-reason'),
                    controller: _reason,
                    maxLength: 200,
                    decoration: InputDecoration(
                      labelText: l10n.reasonLabel,
                      counterText: '',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('return-save'),
                    onPressed: _saving || bad || wanted.isEmpty
                        ? null
                        : () => _save(purchase, total),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(l10n.purSendBack),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(
    AppLocalizations l10n,
    ThemeData theme,
    PurchaseItem item,
    String locale,
    int? read,
  ) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(item.name, style: theme.textTheme.titleSmall),
            Text(
              l10n.purLeftToReturn(
                stockQty(
                  item.returnableThousandths,
                  item.baseUnitName,
                  locale: locale,
                ),
              ),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            if (item.packageFactorThousandths != null) ...[
              Wrap(
                spacing: 8,
                children: [
                  for (final piece in const [false, true])
                    ChoiceChip(
                      key: ValueKey(
                        'return-${piece ? 'piece' : 'package'}-${item.id}',
                      ),
                      label: Text(
                        (piece ? item.baseUnitName : item.unitName) ??
                            l10n.purPiece,
                      ),
                      selected: _byPiece.contains(item.id) == piece,
                      onSelected: (_) => setState(() {
                        if (piece) {
                          _byPiece.add(item.id);
                        } else {
                          _byPiece.remove(item.id);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 4),
            ],
            TextField(
              key: ValueKey('return-qty-${item.id}'),
              controller: _fieldOf(item),
              textInputAction: TextInputAction.next,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: l10n.purHowManyBack,
                suffixText:
                    _inPackages(item) ? item.unitName : item.baseUnitName,
                errorText: read == null ? l10n.purErrTooMuch : null,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      );
}
