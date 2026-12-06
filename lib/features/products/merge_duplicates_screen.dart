import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/product_merge_repository.dart';
import '../../domain/models/currency.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../sale/sale_providers.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import 'products_providers.dart';

/// The groups of active products that share a name once spelling is ignored.
final duplicateGroupsProvider =
    FutureProvider.autoDispose<List<DuplicateGroup>>(
  (ref) => ref.watch(productMergeRepositoryProvider).duplicateGroups(),
);

/// Products → ⋮ → "Merge duplicates": every set of products the shop has
/// twice under two spellings of one name ("أرز" and "ارز"), each with the one
/// to keep picked. Merging moves the barcode, the code, the star and the
/// customer packages to it and deactivates the others; past invoices are
/// left exactly as they are. Behind the PIN when one is set, and logged.
class MergeDuplicatesScreen extends ConsumerStatefulWidget {
  const MergeDuplicatesScreen({super.key});

  @override
  ConsumerState<MergeDuplicatesScreen> createState() =>
      _MergeDuplicatesScreenState();
}

class _MergeDuplicatesScreenState extends ConsumerState<MergeDuplicatesScreen> {
  /// The product to keep, per group (its normalized name), once the owner
  /// picked one; until then the group's suggestion.
  final _keep = <String, int>{};
  bool _busy = false;

  int _keepOf(DuplicateGroup group) {
    final picked = _keep[group.normalizedName];
    if (picked != null &&
        group.products.any((member) => member.product.id == picked)) {
      return picked;
    }
    return group.suggestedKeepId;
  }

  Future<void> _merge(DuplicateGroup group) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // The merge must be finished and shown even if this page is closed
    // while it runs: the container and the repository are taken now.
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = ref.read(productMergeRepositoryProvider);
    final keepId = _keepOf(group);
    final kept = group.products.firstWhere((m) => m.product.id == keepId);
    final others = [
      for (final member in group.products)
        if (member.product.id != keepId) member.product.id!,
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => MergeConfirmDialog(keptName: kept.product.name),
    );
    if (confirmed != true || !mounted) return;
    if (!await requirePinIfSet(context, reason: l10n.pinReasonMergeProducts, permission: Permission.manageProducts)) {
      return;
    }
    if (mounted) setState(() => _busy = true);
    try {
      final result = await repository.merge(keepId: keepId, mergeIds: others);
      container
        ..invalidate(duplicateGroupsProvider)
        ..invalidate(productsListProvider)
        ..invalidate(favoriteProductsProvider)
        ..invalidate(saleSearchResultsProvider)
        ..invalidate(auditLogProvider);
      if (result.accountsMoved > 0) refreshCustomerData(container);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.mergeDone(result.kept.name))),
        );
    } on ProductMergeStockException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(l10n.mergeBlockedStock(
            e.cardsInStock,
            e.productName,
            '${e.cardsInStock}',
          )),
        ));
    } on Object catch (error, stack) {
      // Rolled back whole: nothing was merged.
      reportError(error, stack, context: 'merge duplicates');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.mergeFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final groups = ref.watch(duplicateGroupsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.mergeDuplicatesTitle)),
      body: groups.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => LoadErrorView(error, stack),
        data: (groups) => groups.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n.mergeDuplicatesEmpty,
                    key: const ValueKey('merge-empty'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      l10n.mergeDuplicatesHint,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  for (final group in groups)
                    _GroupCard(
                      key: ValueKey('merge-group-${group.normalizedName}'),
                      group: group,
                      keepId: _keepOf(group),
                      busy: _busy,
                      onKeep: (id) =>
                          setState(() => _keep[group.normalizedName] = id),
                      onMerge: () => _merge(group),
                    ),
                ],
              ),
      ),
    );
  }
}

class _GroupCard extends ConsumerWidget {
  const _GroupCard({
    super.key,
    required this.group,
    required this.keepId,
    required this.busy,
    required this.onKeep,
    required this.onMerge,
  });

  final DuplicateGroup group;
  final int keepId;
  final bool busy;
  final ValueChanged<int> onKeep;
  final VoidCallback onMerge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final currencies =
        ref.watch(currencyMapProvider).value ?? const <String, Currency>{};
    String number(int value) =>
        formatMinor(value, decimals: 0, locale: locale);

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: RadioGroup<int>(
          groupValue: keepId,
          onChanged: (id) {
            if (id != null && !busy) onKeep(id);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final member in group.products)
                RadioListTile<int>(
                  key: ValueKey('merge-keep-${member.product.id}'),
                  value: member.product.id!,
                  title: Row(
                    children: [
                      Flexible(child: Text(member.product.name)),
                      if (member.product.isFavorite) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.star,
                            size: 18, color: theme.colorScheme.secondary),
                      ],
                    ],
                  ),
                  subtitle: Text([
                    () {
                      final currency =
                          currencies[member.product.currencyCode];
                      return formatMinor(
                        member.product.priceMinor,
                        decimals: currency?.decimalPlaces ?? 0,
                        locale: locale,
                        symbol: currency == null
                            ? member.product.currencyCode
                            : (currency.symbol.isEmpty
                                ? currency.code
                                : currency.symbol),
                      );
                    }(),
                    if (member.product.code != null)
                      '#${member.product.code}',
                    if (member.product.barcode != null)
                      ltrIsolate(member.product.barcode!),
                    l10n.mergeTimesSold(
                      member.timesSold,
                      number(member.timesSold),
                    ),
                    if (member.cardsInStock > 0)
                      l10n.stockCount(number(member.cardsInStock)),
                  ].join(' · ')),
                  secondary: member.product.id == keepId
                      ? Chip(
                          label: Text(l10n.mergeKeep),
                          visualDensity: VisualDensity.compact,
                        )
                      : null,
                ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FilledButton.icon(
                    key: ValueKey('merge-go-${group.normalizedName}'),
                    onPressed: busy ? null : onMerge,
                    icon: const Icon(Icons.merge_type),
                    label: Text(l10n.mergeAction),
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

/// "Merge into «name»?" with what that does. Returns true to go ahead.
class MergeConfirmDialog extends StatelessWidget {
  const MergeConfirmDialog({super.key, required this.keptName});

  final String keptName;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('merge-confirm-dialog'),
      scrollable: true,
      title: Text(l10n.mergeConfirmTitle(keptName)),
      content: Text(l10n.mergeConfirmMessage(keptName)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('merge-confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.mergeAction),
        ),
      ],
    );
  }
}
