import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../domain/models/activity.dart';
import '../../l10n/generated/app_localizations.dart';
import '../reports/list_filter_bar.dart';
import '../reports/report_device.dart';
import '../security/audit_providers.dart';
import 'activity_text.dart';

/// What a type of the activity log is called.
String activityKindLabel(AppLocalizations l10n, ActivityKind kind) =>
    switch (kind) {
      ActivityKind.sales => l10n.actKindSales,
      ActivityKind.voids => l10n.actKindVoids,
      ActivityKind.discounts => l10n.actKindDiscounts,
      ActivityKind.prices => l10n.actKindPrices,
      ActivityKind.products => l10n.actKindProducts,
      ActivityKind.customers => l10n.actKindCustomers,
      ActivityKind.debts => l10n.actKindDebts,
      ActivityKind.cash => l10n.actKindCash,
      ActivityKind.stock => l10n.actKindStock,
      ActivityKind.purchases => l10n.actKindPurchases,
      ActivityKind.cards => l10n.actKindCards,
      ActivityKind.deletes => l10n.actKindDeletes,
      ActivityKind.signIns => l10n.actKindSignIns,
      ActivityKind.users => l10n.actKindUsers,
      ActivityKind.settings => l10n.actKindSettings,
      ActivityKind.devices => l10n.actKindDevices,
      ActivityKind.backups => l10n.actKindBackups,
    };

/// The names of the product and the customer a filter is about, by their ids.
final activityProductNameProvider =
    FutureProvider.autoDispose.family<String?, int>(
  (ref, id) async =>
      (await ref.watch(productRepositoryProvider).getById(id))?.name,
);

final activityCustomerNameProvider =
    FutureProvider.autoDispose.family<String?, int>(
  (ref, id) async =>
      (await ref.watch(customerRepositoryProvider).getById(id))?.name,
);

/// WHAT THE FILTER SAYS, in words — for the chips over the list and the head
/// of an exported file. (The dates and the user are said by whoever asks.)
List<({String key, String text, ActivityFilter without})> activityFilterWords(
  AppLocalizations l10n,
  ActivityFilter filter, {
  required String Function(int minor) money,
  required String Function(int no) device,
  required String Function(String action) action,
  String? product,
  String? customer,
}) =>
    [
      if (filter.kind case final kind?)
        (
          key: 'kind',
          text: activityKindLabel(l10n, kind),
          without: filter.copyWith(kind: () => null),
        )
      else if (filter.actions.isNotEmpty)
        (
          key: 'kind',
          text: [for (final of in filter.actions) action(of.db)].join(' · '),
          without: filter.copyWith(kind: () => null),
        ),
      if (filter.deviceNo case final no?)
        (
          key: 'device',
          text: device(no),
          without: filter.copyWith(deviceNo: () => null),
        ),
      if (filter.productId != null)
        (
          key: 'product',
          text: product ?? '…',
          without: filter.copyWith(productId: () => null),
        ),
      if (filter.customerId != null)
        (
          key: 'customer',
          text: customer ?? '…',
          without: filter.copyWith(customerId: () => null),
        ),
      if (filter.minAmount != null || filter.maxAmount != null)
        (
          key: 'amount',
          text: [
            if (filter.minAmount case final min?) '≥ ${money(min)}',
            if (filter.maxAmount case final max?) '≤ ${money(max)}',
          ].join('  '),
          without: filter.copyWith(minAmount: () => null, maxAmount: () => null),
        ),
    ];

/// The choices beside the user and the dates, each with a cross.
class ActivityFilterChips extends ConsumerWidget {
  const ActivityFilterChips({
    super.key,
    required this.filter,
    required this.onChanged,
  });

  final ActivityFilter filter;
  final ValueChanged<ActivityFilter> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final text = ref.watch(activityTextProvider);
    final where = ref.watch(whoWhereProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Wrap(
        spacing: 8,
        children: [
          for (final word in activityFilterWords(
            l10n,
            filter,
            money: text.amount,
            device: (no) =>
                where.deviceInFull(l10n, no) ?? l10n.syncDeviceNo(no),
            action: (db) => auditActionLabel(l10n, db),
            product: switch (filter.productId) {
              final id? => ref.watch(activityProductNameProvider(id)).value,
              null => null,
            },
            customer: switch (filter.customerId) {
              final id? => ref.watch(activityCustomerNameProvider(id)).value,
              null => null,
            },
          ))
            InputChip(
              key: ValueKey('activity-chip-${word.key}'),
              label: Text(word.text, overflow: TextOverflow.ellipsis),
              onDeleted: () => onChanged(word.without),
              onPressed: () => onChanged(word.without),
            ),
        ],
      ),
    );
  }
}

/// THE FILTER: type, device, product, customer, amount. Pops the filter that
/// was put together; the user, the dates and the search are on the list.
class ActivityFilterScreen extends ConsumerStatefulWidget {
  const ActivityFilterScreen({
    super.key,
    required this.filter,
    required this.reader,
  });

  final ActivityFilter filter;
  final ActivityReader reader;

  @override
  ConsumerState<ActivityFilterScreen> createState() =>
      _ActivityFilterScreenState();
}

class _ActivityFilterScreenState extends ConsumerState<ActivityFilterScreen> {
  late ActivityFilter _filter = widget.filter;
  final _min = TextEditingController();
  final _max = TextEditingController();
  bool _filled = false;
  bool _wrong = false;

  int get _decimals => ref.read(baseCurrencyProvider).value?.decimalPlaces ?? 0;

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _show() {
    int? read(TextEditingController field) => field.text.trim().isEmpty
        ? null
        : parseAmountMinor(field.text, decimals: _decimals);
    final min = read(_min);
    final max = read(_max);
    if ((min == null && _min.text.trim().isNotEmpty) ||
        (max == null && _max.text.trim().isNotEmpty)) {
      setState(() => _wrong = true);
      return;
    }
    Navigator.of(context).pop(
      _filter.copyWith(minAmount: () => min, maxAmount: () => max),
    );
  }

  Future<void> _pick({required bool product}) async {
    final id = await Navigator.of(context).push(
      MaterialPageRoute<int>(
        builder: (_) => ActivityPickScreen(product: product),
      ),
    );
    if (id == null || !mounted) return;
    setState(
      () => _filter = product
          ? _filter.copyWith(productId: () => id)
          : _filter.copyWith(customerId: () => id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final devices = ref.watch(whoWhereProvider).devices;
    // The amounts, once the currency's decimals are known.
    if (!_filled && ref.watch(baseCurrencyProvider).hasValue) {
      _filled = true;
      String text(int? minor) =>
          minor == null ? '' : minorToInputText(minor, decimals: _decimals);
      _min.text = text(_filter.minAmount);
      _max.text = text(_filter.maxAmount);
    }
    final product = _filter.productId;
    final customer = _filter.customerId;

    Widget pick({
      required String key,
      required IconData icon,
      required String label,
      required int? id,
      required String? name,
      required VoidCallback open,
      required VoidCallback clear,
    }) =>
        ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(label),
          subtitle: Text(id == null ? l10n.actFilterAny : name ?? '…'),
          trailing: id == null
              ? const Icon(Icons.chevron_right)
              : IconButton(
                  key: ValueKey('$key-clear'),
                  icon: const Icon(Icons.clear),
                  onPressed: clear,
                ),
          onTap: open,
        );

    Widget amount(String key, TextEditingController field, String label) =>
        TextField(
          key: ValueKey(key),
          controller: field,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) {
            if (_wrong) setState(() => _wrong = false);
          },
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.actFilter),
        actions: [
          // In reach however far down the page one is, the keyboard up or not.
          TextButton(
            key: const ValueKey('activity-show'),
            onPressed: _show,
            child: Text(l10n.actFilterShow),
          ),
        ],
      ),
      body: ListView(
        key: const ValueKey('activity-filter-list'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(l10n.actFilterType, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('activity-kind-all'),
                label: Text(l10n.actFilterAny),
                selected: _filter.kind == null && _filter.actions.isEmpty,
                onSelected: (_) => setState(
                  () => _filter = _filter.copyWith(kind: () => null),
                ),
              ),
              for (final kind in ActivityKind.values)
                ChoiceChip(
                  key: ValueKey('activity-kind-${kind.name}'),
                  label: Text(activityKindLabel(l10n, kind)),
                  selected: _filter.kind == kind,
                  onSelected: (_) => setState(
                    () => _filter = _filter.copyWith(kind: () => kind),
                  ),
                ),
            ],
          ),
          if (devices != null && widget.reader.scope.deviceNo == null) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              key: const ValueKey('activity-device'),
              initialValue: _filter.deviceNo ?? -1,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.actFilterDevice,
                border: const OutlineInputBorder(),
              ),
              items: [
                DropdownMenuItem(value: -1, child: Text(l10n.reportDeviceAll)),
                for (final device in devices)
                  DropdownMenuItem(
                    value: device.deviceNo,
                    child: Text(
                      reportDeviceLabel(l10n, device),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (no) => setState(
                () => _filter =
                    _filter.copyWith(deviceNo: () => no == -1 ? null : no),
              ),
            ),
          ],
          const SizedBox(height: 8),
          pick(
            key: 'activity-product',
            icon: Icons.inventory_2_outlined,
            label: l10n.actFilterProduct,
            id: product,
            name: product == null
                ? null
                : ref.watch(activityProductNameProvider(product)).value,
            open: () => _pick(product: true),
            clear: () => setState(
              () => _filter = _filter.copyWith(productId: () => null),
            ),
          ),
          if (featureOn(Feature.customers))
            pick(
              key: 'activity-customer',
              icon: Icons.person_outline,
              label: l10n.actFilterCustomer,
              id: customer,
              name: customer == null
                  ? null
                  : ref.watch(activityCustomerNameProvider(customer)).value,
              open: () => _pick(product: false),
              clear: () => setState(
                () => _filter = _filter.copyWith(customerId: () => null),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: amount('activity-min', _min, l10n.actFilterMin)),
              const SizedBox(width: 12),
              Expanded(child: amount('activity-max', _max, l10n.actFilterMax)),
            ],
          ),
          if (_wrong)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.actFilterAmountWrong,
                key: const ValueKey('activity-amount-wrong'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 24),
          OutlinedButton(
            key: const ValueKey('activity-filter-clear'),
            onPressed: () => Navigator.of(context).pop(
              ActivityFilter(
                from: _filter.from,
                to: _filter.to,
                userId: _filter.userId,
                text: _filter.text,
              ),
            ),
            child: Text(l10n.actFilterClear),
          ),
        ],
      ),
    );
  }
}

/// Which product, or which customer: a search over all of them, the ones
/// switched off too — the log is about the past.
class ActivityPickScreen extends ConsumerStatefulWidget {
  const ActivityPickScreen({super.key, required this.product});

  /// A product; false = a customer.
  final bool product;

  @override
  ConsumerState<ActivityPickScreen> createState() => _ActivityPickScreenState();
}

typedef _Pick = ({int id, String name, String? more});

class _ActivityPickScreenState extends ConsumerState<ActivityPickScreen> {
  Timer? _typing;
  List<_Pick> _found = const [];

  /// Counts the searches: a slow one does not overwrite a later one's result.
  int _run = 0;

  static const int _most = 100;

  @override
  void initState() {
    super.initState();
    unawaited(_find(''));
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  Future<void> _find(String text) async {
    final run = ++_run;
    final List<_Pick> found;
    if (widget.product) {
      found = [
        for (final product in (await ref
                .read(productRepositoryProvider)
                .list(query: text, includeInactive: true))
            .take(_most))
          (id: product.id!, name: product.name, more: product.barcode),
      ];
    } else {
      found = [
        for (final row in await ref
            .read(customerRepositoryProvider)
            .list(query: text, includeInactive: true, limit: _most))
          (
            id: row.customer.id!,
            name: row.customer.name,
            more: row.customer.phone,
          ),
      ];
    }
    if (mounted && run == _run) setState(() => _found = found);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.product ? l10n.actFilterProduct : l10n.actFilterCustomer,
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              key: const ValueKey('activity-pick-search'),
              autofocus: true,
              onChanged: (text) {
                _typing?.cancel();
                _typing = Timer(
                  const Duration(milliseconds: 250),
                  () => unawaited(_find(text)),
                );
              },
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('activity-pick-list'),
              itemCount: _found.length,
              itemBuilder: (context, index) {
                final item = _found[index];
                return ListTile(
                  key: ValueKey('activity-pick-${item.id}'),
                  title: Text(item.name),
                  subtitle: switch (item.more) {
                    final more? when more.isNotEmpty =>
                      Text(more, textDirection: TextDirection.ltr),
                    _ => null,
                  },
                  onTap: () => Navigator.of(context).pop(item.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
