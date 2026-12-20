import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/user_session.dart';
import 'stock_providers.dart';

/// A quantity at the end of a row: never more than 42 % of it. One of many
/// digits with a long unit at a large system font is scaled down, and the
/// product's name keeps its place.
class StockQtyText extends StatelessWidget {
  const StockQtyText(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.42,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
          ),
        ),
      );
}

/// "312 of 1,840 counted", with a bar. Nothing once everything is.
class StockProgressLine extends ConsumerWidget {
  const StockProgressLine({super.key, required this.progress});

  final StockProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (progress.products == 0 || progress.counted >= progress.products) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    return Padding(
      key: const ValueKey('stock-progress'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.stkProgress(
              number(progress.counted),
              number(progress.products),
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: progress.counted / progress.products,
          ),
        ],
      ),
    );
  }
}

/// THE HOME SCREEN'S LINE about stock: how many products are at or under
/// their minimum. No height at all while stock is off, while none is low,
/// and for a user who may not see the stock. No pop-up anywhere (design
/// §11.1).
class HomeLowStockCard extends ConsumerWidget {
  const HomeLowStockCard({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.inventory) ||
        !ref.watch(
          userSessionProvider
              .select((session) => session.allows(Permission.viewStock)),
        )) {
      return const SizedBox.shrink();
    }
    final low = ref.watch(stockLowCountProvider).value ?? 0;
    if (low == 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        key: const ValueKey('home-low-stock'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: Icon(
            Icons.production_quantity_limits,
            color: theme.colorScheme.error,
          ),
          title: Text(
            l10n.stkHomeLow(formatMinor(low, decimals: 0, locale: locale)),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpen,
        ),
      ),
    );
  }
}
