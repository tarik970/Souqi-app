import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/sale_costing.dart';
import '../../domain/models/purchase.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sale/sale_providers.dart' show currencyContextProvider;
import '../security/admin_lock.dart';
import '../stock/stock_providers.dart';
import '../users/authorize.dart';
import 'cost_providers.dart';
import 'package_edit_screen.dart' show packageExampleText;

/// "CORRECT THE COST" (app 2.0.1, docs/inventory-design.md §7.5): the cost of
/// a product that has an AVERAGE is not a field any more — it comes from
/// what was bought. When it is wrong, it starts again from the price typed
/// here; what was sold keeps the cost it was sold with.
///
/// ONE COST FOR THE GOODS (app 2.0.5): a carton and its pieces are the same
/// goods, so a package has no average of its own — its cost is the average ×
/// what it holds. But it may be TYPED by the package, as the supplier's
/// price list has it: "a carton costs 1,000" starts the average at 1,000 ÷
/// 12 for a piece, kept to a millionth, so that the carton costs exactly
/// what was typed. [package]: the one to begin with (the page of a package;
/// it need not be saved yet).
///
/// False = cancelled, not allowed, or not saved (said).
Future<bool> correctCost(
  BuildContext context, {
  required int productId,
  required String name,
  CostUnit? package,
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
  final units = await _unitsOf(container, productId, package);
  if (!context.mounted) return false;
  final currency = ctx.lookup(cost.currencyCode ?? '') ?? ctx.base;
  final typed = await showDialog<CostCorrection>(
    context: context,
    builder: (_) => CorrectCostDialog(
      name: name,
      currencyCode: currency.code,
      decimals: currency.decimalPlaces,
      costMinor: cost.costMinor,
      averageE6: cost.averageE6,
      units: units,
      start: package == null ? 0 : units.indexOf(package),
    ),
  );
  if (typed == null || !context.mounted) return false;
  final of = typed.unit;
  final products = container.read(productRepositoryProvider);
  final saved = await runSave<bool>(
    context,
    () async {
      await products.setCost(
        productId,
        costMinor: typed.costMinor,
        currencyCode: currency.code,
        reason: typed.reason,
        package: switch (of?.factorThousandths) {
          final factor? => (name: of!.name, factorThousandths: factor),
          null => null,
        },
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

/// What a cost is typed for: the product's own unit (no factor), or a
/// package of [factorThousandths] of them.
typedef CostUnit = ({String name, int? factorThousandths});

/// The product's own unit, then its packages — and [also], when it is none of
/// them. Only the unit itself while packages are switched off.
Future<List<CostUnit>> _unitsOf(
  ProviderContainer container,
  int productId,
  CostUnit? also,
) async {
  final locale = container.read(appLocaleProvider).languageCode;
  final units = await container.read(unitsProvider.future);
  String named(int? id) {
    for (final unit in units) {
      if (unit.id == id) return unit.nameFor(locale);
    }
    return '';
  }

  final product =
      await container.read(productRepositoryProvider).getById(productId);
  final out = <CostUnit>[
    (name: named(product?.unitId), factorThousandths: null),
    if (featureOn(Feature.packages))
      for (final package in await container
          .read(pricingRepositoryProvider)
          .packagesOf(productId))
        (
          name: named(package.unitId),
          factorThousandths: package.factorThousandths,
        ),
  ];
  if (also != null && !out.contains(also)) out.add(also);
  return out;
}

/// [unit]: null = the product's own.
typedef CostCorrection = ({int costMinor, String reason, CostUnit? unit});

class CorrectCostDialog extends StatefulWidget {
  const CorrectCostDialog({
    super.key,
    required this.name,
    required this.currencyCode,
    required this.decimals,
    this.costMinor,
    this.averageE6,
    this.units = const [],
    this.start = 0,
  });

  final String name;
  final String currencyCode;
  final int decimals;
  final int? costMinor;

  /// The average as exactly as it is kept: what a package of [units] costs
  /// today.
  final int? averageE6;

  /// The product's own unit and its packages; the choice shows from two on.
  final List<CostUnit> units;

  /// The one of [units] to begin with.
  final int start;

  @override
  State<CorrectCostDialog> createState() => _CorrectCostDialogState();
}

class _CorrectCostDialogState extends State<CorrectCostDialog> {
  late int _unit = widget.start;
  late final _cost = TextEditingController(text: _today);

  int? get _factor =>
      widget.units.isEmpty ? null : widget.units[_unit].factorThousandths;

  /// What the chosen unit costs today, as the field shows it.
  String get _today {
    final average = widget.averageE6;
    final cost = average == null
        ? (_factor == null ? widget.costMinor : null)
        : packageCostMinorOf(average, factorThousandths: _factor);
    return cost == null ? '' : minorToInputText(cost, decimals: widget.decimals);
  }

  void _pickUnit(int index) {
    // (What was typed stays; what the field said by itself follows.)
    final untouched = _cost.text == _today;
    setState(() {
      _unit = index;
      _costError = null;
      if (untouched) _cost.text = _today;
    });
  }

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
    Navigator.of(context).pop((
      costMinor: cost,
      reason: reason,
      unit: _factor == null ? null : widget.units[_unit],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = l10n.localeName;
    final factor = _factor;
    final typed = parseAmountMinor(_cost.text, decimals: widget.decimals);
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
          if (widget.units.length > 1) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: const ValueKey('correct-cost-unit'),
              initialValue: _unit,
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.costCorrectOf),
              items: [
                for (final (index, unit) in widget.units.indexed)
                  DropdownMenuItem(
                    value: index,
                    child: Text(
                      unit.factorThousandths == null
                          ? unit.name
                          : packageExampleText(
                              l10n,
                              locale,
                              unitName: unit.name,
                              factorThousandths: unit.factorThousandths!,
                              baseUnitName: widget.units.first.name,
                            ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (index) {
                if (index != null) _pickUnit(index);
              },
            ),
          ],
          const SizedBox(height: 12),
          SelectAllOnFocus(
            controller: _cost,
            child: TextField(
              key: const ValueKey('correct-cost-field'),
              controller: _cost,
              textInputAction: TextInputAction.next,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              // (The line under the field follows what is typed.)
              onChanged: (_) => setState(() => _costError = null),
              decoration: InputDecoration(
                labelText: l10n.stkCostOne(widget.currencyCode),
                helperText: factor == null || typed == null
                    ? null
                    : l10n.costCorrectEach(
                        formatMinor(
                          minorOfE6(
                            unitCostE6From(typed, factorThousandths: factor),
                          ),
                          decimals: widget.decimals,
                          locale: locale,
                          symbol: widget.currencyCode,
                        ),
                        widget.units.first.name,
                      ),
                helperMaxLines: 3,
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
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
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
