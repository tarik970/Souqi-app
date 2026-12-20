import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart' show normalizeName;
import '../../data/repositories/product_group_repository.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/product_group.dart';
import '../../l10n/generated/app_localizations.dart';

/// PRODUCT GROUPS ON THE SCREENS (app 2.0.1, docs/inventory-design.md,
/// decision Q14): for a shop that keeps stock. Until it has made a group
/// nothing anywhere looks different.

final productGroupRepositoryProvider = Provider<ProductGroupRepository>(
  (ref) => ProductGroupRepository(ref.watch(databaseProvider).db),
);

/// The groups that are offered, by name; empty while stock is off.
final productGroupsProvider = FutureProvider.autoDispose<List<ProductGroup>>(
  (ref) async => !featureOn(Feature.inventory)
      ? const <ProductGroup>[]
      : await ref.watch(productGroupRepositoryProvider).list(),
);

/// All of them, the switched-off ones last: the page of the groups.
final allProductGroupsProvider =
    FutureProvider.autoDispose<List<ProductGroup>>(
  (ref) => ref.watch(productGroupRepositoryProvider).list(all: true),
);

/// The group a report is about; null = everything. Forgotten when its page
/// is closed.
class ProductGroupChoice extends Notifier<int?> {
  @override
  int? build() => null;

  void set(int? groupId) => state = groupId;
}

void refreshProductGroups(ProviderContainer container) {
  container
    ..invalidate(productGroupsProvider)
    ..invalidate(allProductGroupsProvider);
}

/// ONE GROUP ONLY: a row of chips above a list or a report. Nothing at all
/// while the shop has no groups. [selected] null = everything,
/// [ProductRepository.withoutGroup] = the products in none.
class ProductGroupBar extends ConsumerWidget {
  const ProductGroupBar({
    super.key,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
  });

  final int? selected;
  final ValueChanged<int?> onSelected;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final groups =
        ref.watch(productGroupsProvider).value ?? const <ProductGroup>[];
    if (groups.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        key: const ValueKey('product-group-bar'),
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(
          children: [
            for (final (id, label) in [
              (null, l10n.grpAll),
              for (final group in groups) (group.id, group.name),
              (ProductRepository.withoutGroup, l10n.grpNone),
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: ChoiceChip(
                  key: ValueKey('product-group-${id ?? 'all'}'),
                  label: Text(label),
                  selected: selected == id,
                  onSelected: (_) => onSelected(id),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// THE GROUP OF A PRODUCT, in its form: a list of the shop's groups with
/// "none" and "new group".
class ProductGroupField extends ConsumerWidget {
  const ProductGroupField({
    super.key,
    required this.groupId,
    required this.onChanged,
  });

  final int? groupId;
  final ValueChanged<int?> onChanged;

  static const int _new = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // (The switched-off one a product still has is shown as it is.)
    final all =
        ref.watch(allProductGroupsProvider).value ?? const <ProductGroup>[];
    final groups = [
      for (final group in all)
        if (group.isActive || group.id == groupId) group,
    ];
    final known = groups.any((group) => group.id == groupId);
    return DropdownButtonFormField<int?>(
      key: ValueKey('product-group-field-$groupId-${groups.length}'),
      initialValue: known ? groupId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.grpField,
        border: const OutlineInputBorder(),
      ),
      items: [
        DropdownMenuItem<int?>(child: Text(l10n.grpNone)),
        for (final group in groups)
          DropdownMenuItem<int?>(
            value: group.id,
            child: Text(
              group.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        DropdownMenuItem<int?>(
          value: _new,
          child: Text(
            l10n.grpNew,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ],
      onChanged: (id) async {
        if (id != _new) {
          onChanged(id);
          return;
        }
        final container = ProviderScope.containerOf(context, listen: false);
        final name = await showDialog<String>(
          context: context,
          builder: (_) => const ProductGroupNameDialog(),
        );
        if (name == null) {
          // (Back to what it was: the field had "new group" chosen.)
          onChanged(groupId);
          container.invalidate(allProductGroupsProvider);
          return;
        }
        final made =
            await container.read(productGroupRepositoryProvider).create(name);
        refreshProductGroups(container);
        onChanged(made);
      },
    );
  }
}

/// The name of a group, new or another one. Pops the text.
class ProductGroupNameDialog extends StatefulWidget {
  const ProductGroupNameDialog({super.key, this.name});

  /// Null = a new group.
  final String? name;

  @override
  State<ProductGroupNameDialog> createState() => _ProductGroupNameDialogState();
}

class _ProductGroupNameDialogState extends State<ProductGroupNameDialog> {
  late final _name = TextEditingController(text: widget.name ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final text = _name.text.trim();
    if (normalizeName(text).isEmpty) {
      setState(() => _error = AppLocalizations.of(context).grpNameRequired);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('product-group-dialog'),
      scrollable: true,
      title: Text(widget.name == null ? l10n.grpNew : l10n.grpRename),
      content: TextField(
        key: const ValueKey('product-group-name'),
        controller: _name,
        autofocus: true,
        maxLength: 60,
        textInputAction: TextInputAction.done,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          labelText: l10n.grpName,
          errorText: _error,
          counterText: '',
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('product-group-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
