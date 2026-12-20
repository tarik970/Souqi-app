import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../products/product_groups.dart';
import '../security/admin_lock.dart';
import 'stock_providers.dart';
import 'stock_text.dart';

/// WHAT THE GOODS ARE WORTH (app 2.0.0, docs/inventory-design.md §19.1): the
/// counted products at their cost, the most valuable first. Products below
/// zero are listed apart and not subtracted — they are a mistake to look
/// at, not goods —, and products without a cost are counted, never guessed.
///
/// Behind "see costs", like every cost.
class StockValueScreen extends StatelessWidget {
  const StockValueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AdminLockGate(
      permission: Permission.viewCostProfit,
      title: AppLocalizations.of(context).stkValueTitle,
      child: const StockValueView(),
    );
  }
}

class StockValueView extends ConsumerWidget {
  const StockValueView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final value = ref.watch(stockValueProvider);
    final check = ref.watch(stockCostCheckProvider).value;

    Widget line(StockValueLine line) => ListTile(
          key: ValueKey('stock-value-${line.productId}'),
          dense: true,
          title: Text(line.name),
          subtitle: Text(
            stockQty(
              line.qtyThousandths,
              line.unitAr == null && line.unitEn == null
                  ? null
                  : localizedName(
                      ar: line.unitAr ?? line.unitEn!,
                      en: line.unitEn ?? line.unitAr!,
                      languageCode: locale,
                    ),
              locale: locale,
            ),
          ),
          trailing: line.qtyThousandths < 0
              ? null
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.45,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      line.valueBaseMinor == null
                          ? '–'
                          : money(line.valueBaseMinor!),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
        );

    Widget body(StockValueReport report) {
      if (report.lines.isEmpty && report.belowZero.isEmpty) {
        return Center(
          child: Text(
            l10n.stkValueEmpty,
            key: const ValueKey('stock-value-empty'),
          ),
        );
      }
      return ListView.builder(
        key: const ValueKey('stock-value-list'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        // The head, the products, and — when there are any — a heading and
        // the products below zero.
        itemCount: 1 +
            report.lines.length +
            (report.belowZero.isEmpty ? 0 : 1 + report.belowZero.length),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(l10n.stkValueTotal, style: theme.textTheme.titleSmall),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      money(report.totalBaseMinor),
                      key: const ValueKey('stock-value-total'),
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (report.unknownCost > 0)
                    Text(
                      l10n.stkValueUnknown(
                        formatMinor(
                          report.unknownCost,
                          decimals: 0,
                          locale: locale,
                        ),
                      ),
                      key: const ValueKey('stock-value-unknown'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  // A counter shows what it has heard of so far.
                  if (stockIsACopy)
                    Text(
                      l10n.stkValueDevice(
                        paperDateTime(
                          ref.watch(clockProvider)().toLocal(),
                          language: locale,
                        ),
                      ),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  if (check != null) _CostCheckCard(check: check, money: money.call),
                ],
              ),
            );
          }
          if (index <= report.lines.length) return line(report.lines[index - 1]);
          final below = index - report.lines.length - 1;
          if (below > 0) return line(report.belowZero[below - 1]);
          return Padding(
            key: const ValueKey('stock-value-below'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.stkValueBelow,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
                Text(
                  l10n.stkValueBelowHint,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.stkValueTitle)),
      body: Column(
        children: [
          ProductGroupBar(
            selected: ref.watch(stockValueGroupProvider),
            onSelected: ref.read(stockValueGroupProvider.notifier).set,
          ),
          Expanded(
            child: value.when(
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => LoadErrorView(error, stack),
              data: body,
            ),
          ),
        ],
      ),
    );
  }
}

/// WHERE THE VALUE COMES FROM (app 2.0.1, docs/inventory-design.md §7.5):
/// opening + purchases − cost of goods sold − losses, and what the goods are
/// worth now. They need not be equal — a cost corrected by hand, a first
/// cost filled in later —: the difference is shown, never hidden.
class _CostCheckCard extends StatelessWidget {
  const _CostCheckCard({required this.check, required this.money});

  final StockCostCheck check;
  final String Function(int) money;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget row(
      String name,
      String label,
      int minor, {
      bool minus = false,
      bool bold = false,
    }) {
      final shown = minus ? -minor : minor;
      final style = bold
          ? theme.textTheme.titleSmall
          : theme.textTheme.bodyMedium;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label, style: style)),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money(shown),
                  key: ValueKey('cost-check-$name'),
                  style: style,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      key: const ValueKey('stock-cost-check'),
      margin: const EdgeInsets.only(top: 16),
      child: ExpansionTile(
        shape: const Border(),
        title: Text(l10n.stkCheckTitle, style: theme.textTheme.titleSmall),
        subtitle: Text(
          check.differenceBaseMinor == 0
              ? l10n.stkCheckEven
              : l10n.stkCheckDiffers(money(check.differenceBaseMinor)),
          key: const ValueKey('cost-check-result'),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          row('opening', l10n.stkCheckOpening, check.openingBaseMinor),
          row('purchases', l10n.stkCheckPurchases, check.purchasesBaseMinor),
          row('sales', l10n.stkCheckSales, check.salesBaseMinor, minus: true),
          row(
            'losses',
            l10n.stkCheckLosses,
            check.lossesBaseMinor,
            minus: true,
          ),
          if (check.otherBaseMinor != 0)
            row('other', l10n.stkCheckOther, check.otherBaseMinor),
          const Divider(height: 12),
          row(
            'expected',
            l10n.stkCheckExpected,
            check.expectedBaseMinor,
            bold: true,
          ),
          row('now', l10n.stkCheckNow, check.nowBaseMinor, bold: true),
          const SizedBox(height: 4),
          Text(l10n.stkCheckHint, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
