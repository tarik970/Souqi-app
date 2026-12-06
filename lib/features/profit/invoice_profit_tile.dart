import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/profit_repository.dart';
import '../../domain/models/invoice.dart';
import '../../l10n/generated/app_localizations.dart';
import '../returns/returns_providers.dart';
import '../security/admin_lock.dart';
import 'profit_providers.dart';
import 'profit_widgets.dart';

/// THE PROFIT OF ONE INVOICE, on its page in the archive (app 1.2.0).
///
/// COLLAPSED until asked for: an invoice is opened with a customer at the
/// counter, and what the shop earned on it is not theirs to read. "Show
/// profit" asks for the PIN first when "PIN to open settings, archive and
/// statistics" is on ([requireAdminAccess]) — and when that session locks
/// again, the figures fold away with it.
///
/// Nothing at all while the profit reports are off.
///
/// What it shows is the invoice AS IT STANDS: net of everything returned
/// from it since. A voided invoice made nothing; an invoice saved before
/// version 1.2.0 carries no cost and says so.
class InvoiceProfitTile extends ConsumerStatefulWidget {
  const InvoiceProfitTile({super.key, required this.invoice});

  final Invoice invoice;

  @override
  ConsumerState<InvoiceProfitTile> createState() => _InvoiceProfitTileState();
}

class _InvoiceProfitTileState extends ConsumerState<InvoiceProfitTile> {
  bool _asked = false;

  Future<void> _show() async {
    if (!await requireAdminAccess(
          context,
          permission: Permission.viewCostProfit,
        ) ||
        !mounted) {
      return;
    }
    setState(() => _asked = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!featureOn(Feature.profit)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Open only while the door is: with the lock on, a session that ran out
    // folds the figures away again.
    final locked = (ref.watch(adminRequirePinProvider).value ?? true) &&
        !ref.watch(
          adminSessionOf(
            Permission.viewCostProfit,
            multiUser: ref.watch(multiUserProvider),
          ),
        );
    final open = _asked && !locked;

    return Card(
      key: const ValueKey('invoice-profit'),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: open
          ? _Figures(
              invoice: widget.invoice,
              onHide: () => setState(() => _asked = false),
            )
          : ListTile(
              key: const ValueKey('invoice-profit-show'),
              leading: Icon(
                Icons.trending_up,
                color: theme.colorScheme.outline,
              ),
              title: Text(l10n.profitInvoiceShow),
              trailing: const Icon(Icons.expand_more),
              onTap: _show,
            ),
    );
  }
}

class _Figures extends ConsumerWidget {
  const _Figures({required this.invoice, required this.onHide});

  final Invoice invoice;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final base = ref.watch(baseCurrencyProvider).value;
    final profit = ref.watch(invoiceProfitProvider(invoice.id!));
    final hasReturns =
        (ref.watch(invoiceReturnsProvider(invoice.id!)).value ?? const [])
            .isNotEmpty;

    String money(int minor) => formatMinor(
          minor,
          decimals: base?.decimalPlaces ?? 0,
          locale: locale,
          symbol: base == null
              ? ''
              : (base.symbol.isEmpty ? base.code : base.symbol),
        );

    List<Widget> figures(InvoiceProfit data) {
      if (invoice.isVoided) {
        return [
          Text(
            l10n.profitInvoiceVoided,
            key: const ValueKey('invoice-profit-voided'),
          ),
        ];
      }
      if (!data.hasSnapshots) {
        return [
          Text(
            l10n.profitInvoiceNoData,
            key: const ValueKey('invoice-profit-no-data'),
          ),
        ];
      }
      final values = data.figures;
      return [
        ProfitFigureRow(
          label: l10n.profitNetSales,
          hint: l10n.profitNetSalesHint,
          value: money(values.netSalesBaseMinor),
          valueKey: const ValueKey('invoice-profit-net-sales'),
        ),
        if (values.hasCost) ...[
          ProfitFigureRow(
            label: l10n.profitCogs,
            value: money(values.cogsBaseMinor),
            valueKey: const ValueKey('invoice-profit-cost'),
          ),
          ProfitFigureRow(
            label: l10n.profitGross,
            hint: marginLine(l10n, values, locale),
            value: money(values.grossProfitBaseMinor),
            big: true,
            color: profitColor(theme, values.grossProfitBaseMinor),
            valueKey: const ValueKey('invoice-profit-gross'),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              l10n.profitCostUnknown,
              key: const ValueKey('invoice-profit-unknown'),
              style: theme.textTheme.titleMedium,
            ),
          ),
        // Lines without a cost, beside lines with one.
        if (values.hasCost && data.unknownCostLines > 0)
          ProfitNote(
            key: const ValueKey('invoice-profit-unknown-lines'),
            icon: Icons.info_outline,
            text: l10n.profitInvoiceUnknownLines(
              data.unknownCostLines,
              formatMinor(data.unknownCostLines, decimals: 0, locale: locale),
            ),
          ),
        if (hasReturns)
          ProfitNote(
            key: const ValueKey('invoice-profit-after-returns'),
            icon: Icons.assignment_return_outlined,
            text: l10n.profitInvoiceAfterReturns,
          ),
      ];
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.profitInvoiceTitle,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton(
                key: const ValueKey('invoice-profit-hide'),
                tooltip: MaterialLocalizations.of(context).expandedIconTapHint,
                icon: const Icon(Icons.expand_less),
                onPressed: onHide,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: profit.when(
              skipLoadingOnReload: true,
              loading: () => const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, stack) => LoadErrorView(e, stack),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: figures(data),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
