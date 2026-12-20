import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/debt.dart' show AgingClock;
import '../../domain/models/permission.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../debts/debt_widgets.dart' show formatDay;
import '../users/authorize.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_account_screen.dart';

/// Opens "To pay" — behind `paySuppliers`.
Future<void> openToPay(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.paySuppliers, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const ToPayScreen()),
  );
}

/// "TO PAY" (app 2.0.1, docs/inventory-design.md §8.4): every purchase that
/// is not paid in full yet, the soonest due first. Payments pay the oldest
/// purchase first, so what is listed is what is really left.
class ToPayScreen extends ConsumerWidget {
  const ToPayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final money = ref.watch(anyMoneyProvider);
    final owed = ref.watch(owedToSuppliersProvider).value ?? const <MoneyOf>[];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.purToPay)),
      body: ref.watch(toPayProvider(null)).when(
            skipLoadingOnReload: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) => LoadErrorView(error, stack),
            data: (open) => open.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.purNothingToPay,
                        key: const ValueKey('to-pay-empty'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    key: const ValueKey('to-pay-list'),
                    padding: EdgeInsets.only(
                      bottom: 16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          l10n.purWeOwe(owed.map(money.of).join(' + ')),
                          key: const ValueKey('to-pay-total'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      for (final (index, line) in open.indexed)
                        ToPayTile(
                          key: ValueKey('to-pay-$index'),
                          line: line,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => SupplierAccountScreen(
                                supplierId: line.supplier.id,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
    );
  }
}

/// One thing to pay: what is left of it, and when it is due.
class ToPayTile extends ConsumerWidget {
  const ToPayTile({
    super.key,
    required this.line,
    this.onTap,
    this.withSupplier = true,
  });

  final ToPay line;
  final VoidCallback? onTap;

  /// Who it is owed to (left out on their own page).
  final bool withSupplier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final late = line.isOverdue(AgingClock(ref.watch(clockProvider)()));
    final what = supplierEntryText(
      l10n,
      SupplierEntry(
        id: 0,
        supplierId: line.supplier.id,
        type: line.type,
        direction: 1,
        amountMinor: line.amountMinor,
        currencyCode: line.currencyCode,
        datedAt: line.datedAt,
        docNo: line.docNo,
      ),
    );
    return ListTile(
      title: Text(withSupplier ? supplierName(l10n, line.supplier) : what),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            [
              if (withSupplier) what,
              formatDay(line.datedAt, locale),
              if (line.unpaidMinor != line.amountMinor)
                l10n.purOf(money(line.amountMinor, line.currencyCode)),
            ].join(' · '),
          ),
          if (line.dueAt case final due?)
            Text(
              late
                  ? l10n.purWasDue(formatDay(due, locale))
                  : l10n.purDue(formatDay(due, locale)),
              style: TextStyle(color: late ? theme.colorScheme.error : null),
            ),
        ],
      ),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.4,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            money(line.unpaidMinor, line.currencyCode),
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}
