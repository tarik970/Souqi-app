import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/sale_costing.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sale/sale_providers.dart' show currencyContextProvider;
import '../security/admin_lock.dart';
import '../stock/stock_providers.dart';
import '../users/authorize.dart';
import 'cost_providers.dart';

/// "CORRECT THE COST" (app 2.0.1, docs/inventory-design.md §7.5): the cost of
/// a product that has an AVERAGE is not a field any more — it comes from
/// what was bought. When it is wrong, it starts again from the price typed
/// here; what was sold keeps the cost it was sold with.
///
/// False = cancelled, not allowed, or not saved (said).
Future<bool> correctCost(
  BuildContext context, {
  required int productId,
  required String name,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await requireAdminAccess(
        context,
        permission: Permission.viewCostProfit,
      ) ||
      !context.mounted) {
    return false;
  }
  if (!await authorize(context, Permission.manageProducts) ||
      !context.mounted) {
    return false;
  }
  final cost = await SaleCosting.costOf(
    container.read(databaseProvider).db,
    productId,
  );
  final ctx = await container.read(currencyContextProvider.future);
  if (!context.mounted) return false;
  final currency = ctx.lookup(cost.currencyCode ?? '') ?? ctx.base;
  final typed = await showDialog<CostCorrection>(
    context: context,
    builder: (_) => CorrectCostDialog(
      name: name,
      currencyCode: currency.code,
      decimals: currency.decimalPlaces,
      costMinor: cost.costMinor,
    ),
  );
  if (typed == null || !context.mounted) return false;
  final products = container.read(productRepositoryProvider);
  final saved = await runSave<bool>(
    context,
    () async {
      await products.setCost(
        productId,
        costMinor: typed.costMinor,
        currencyCode: currency.code,
        reason: typed.reason,
      );
      return true;
    },
    what: 'correct cost',
  );
  if (saved != true) return false;
  refreshCosts(container);
  refreshStockData(container);
  return true;
}

typedef CostCorrection = ({int costMinor, String reason});

class CorrectCostDialog extends StatefulWidget {
  const CorrectCostDialog({
    super.key,
    required this.name,
    required this.currencyCode,
    required this.decimals,
    this.costMinor,
  });

  final String name;
  final String currencyCode;
  final int decimals;
  final int? costMinor;

  @override
  State<CorrectCostDialog> createState() => _CorrectCostDialogState();
}

class _CorrectCostDialogState extends State<CorrectCostDialog> {
  late final _cost = TextEditingController(
    text: widget.costMinor == null
        ? ''
        : minorToInputText(widget.costMinor!, decimals: widget.decimals),
  );
  final _reason = TextEditingController();
  String? _costError;
  String? _reasonError;

  @override
  void dispose() {
    _cost.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final cost = parseAmountMinor(_cost.text, decimals: widget.decimals);
    final reason = _reason.text.trim();
    setState(() {
      _costError = cost == null ? l10n.costInvalid : null;
      _reasonError = reason.isEmpty ? l10n.costCorrectReasonRequired : null;
    });
    if (cost == null || reason.isEmpty) return;
    Navigator.of(context).pop((costMinor: cost, reason: reason));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('correct-cost-dialog'),
      scrollable: true,
      title: Text(l10n.costCorrect),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name),
          const SizedBox(height: 4),
          Text(
            l10n.costCorrectText,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          SelectAllOnFocus(
            controller: _cost,
            child: TextField(
              key: const ValueKey('correct-cost-field'),
              controller: _cost,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) {
                if (_costError != null) setState(() => _costError = null);
              },
              decoration: InputDecoration(
                labelText: l10n.stkCostOne(widget.currencyCode),
                errorText: _costError,
                errorMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('correct-cost-reason'),
            controller: _reason,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              if (_reasonError != null) setState(() => _reasonError = null);
            },
            decoration: InputDecoration(
              labelText: l10n.costCorrectReason,
              errorText: _reasonError,
              errorMaxLines: 3,
              counterText: '',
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
          key: const ValueKey('correct-cost-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
