import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/device_gate.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import 'code_widgets.dart';
import 'voucher_providers.dart';

/// Unsold codes past their expiry date. They are never sold automatically;
/// they wait here for the owner to decide: void them (written off), or —
/// when the date was simply wrong — correct the batch's expiry from the
/// product's stock screen, which puts them back on sale.
class ExpiredCodesScreen extends ConsumerWidget {
  const ExpiredCodesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final products = ref.watch(expiredProductsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.expiredCodesTitle)),
      body: HubOnlyBody(
        text: l10n.hubOnlyCardCodes,
        child: products.when(
        skipLoadingOnReload: true,
        loading: () => const SizedBox.shrink(),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  l10n.expiredEmpty,
                  key: const ValueKey('expired-empty'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          // One card per product, the longest expired first — each with
          // ITS count, whatever part of its codes has been read.
          return ListView.builder(
            key: const ValueKey('expired-list'),
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: items.length,
            itemBuilder: (context, index) =>
                _ExpiredGroup(product: items[index]),
          );
        },
      ),
      ),
    );
  }
}

/// One product's expired codes: how many there are — ALL of them, counted
/// by the database (app 1.4.5: the list used to stop at 500 codes and the
/// count with it, while "Void expired" voided every one) — and the codes
/// themselves a page at a time.
class _ExpiredGroup extends ConsumerWidget {
  const _ExpiredGroup({required this.product});

  final ExpiredProduct product;

  Future<void> _voidAll(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final locale = container.read(appLocaleProvider).languageCode;
    String count(int value) => formatMinor(value, decimals: 0, locale: locale);

    final reason = await showDialog<String>(
      context: context,
      builder: (_) => ReasonDialog(
        title: l10n.voidExpiredTitle,
        message: l10n.voidExpiredMessage(
          product.count,
          count(product.count),
          product.productName,
        ),
        confirmLabel: l10n.voidExpiredAction,
      ),
    );
    if (reason == null || !context.mounted) return;
    if (!await requirePin(context, reason: l10n.pinReasonCodes, permission: Permission.cardCodes)) return;

    final voided = await container
        .read(voucherRepositoryProvider)
        .voidExpired(productId: product.productId, reason: reason);
    refreshVoucherData(container);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.expiredVoided(voided, count(voided)))),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final list = ref.watch(expiredCodesProvider(product.productId)).value;
    final codes = list?.codes ?? const <VoucherCodeView>[];

    return Card(
      key: ValueKey('expired-product-${product.productId}'),
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              product.productName,
              style: theme.textTheme.titleMedium,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              l10n.cardsCount(
                product.count,
                formatMinor(product.count, decimals: 0, locale: locale),
              ),
              key: ValueKey('expired-count-${product.productId}'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          for (final code in codes) CodeTile(code: code, dense: true),
          if (list != null && list.hasMore)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: TextButton(
                key: ValueKey('expired-more-${product.productId}'),
                onPressed: list.loadingMore
                    ? null
                    : () => ref
                        .read(expiredCodesProvider(product.productId).notifier)
                        .loadMore(),
                child: Text(l10n.loadMore),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: OutlinedButton.icon(
              key: ValueKey('expired-void-${product.productId}'),
              // (Written off on the main device only.)
              onPressed: DeviceGate.isClient ? null : () => _voidAll(context),
              icon: const Icon(Icons.block),
              label: Text(l10n.voidExpiredAction),
            ),
          ),
        ],
      ),
    );
  }
}
