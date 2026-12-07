import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/audit_repository.dart';
import '../../data/repositories/pricing_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../products/product_picker_screen.dart';
import '../security/audit_providers.dart';
import '../security/pin_dialogs.dart';
import 'customers_providers.dart';

/// What the price dialog pops with: which unit of the product (0 = its base
/// unit, otherwise a package's id) and the price, in the product's currency.
typedef SpecialPriceChoice = ({int packageId, int priceMinor});

/// One unit a special price can be for, as the dialog lists it.
typedef SpecialPriceUnit = ({int packageId, String label});

/// A customer's SPECIAL PRICES (wholesale, price levels on): the products
/// this customer buys at a price agreed with them — for the base unit or,
/// with packages on, for one of the product's packages.
///
/// A special price comes before the customer's price level, which comes
/// before Retail; the page says so in one line.
///
/// Every change — add, edit, remove — asks for the PIN when one is set and
/// is written to the audit log in the same transaction as the price.
class SpecialPricesScreen extends ConsumerStatefulWidget {
  const SpecialPricesScreen({super.key, required this.customerId});

  final int customerId;

  @override
  ConsumerState<SpecialPricesScreen> createState() =>
      _SpecialPricesScreenState();
}

class _SpecialPricesScreenState extends ConsumerState<SpecialPricesScreen> {
  bool _busy = false;

  int get _id => widget.customerId;

  /// Add: the product first, then its unit and price.
  Future<void> _add() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final product = await Navigator.of(context).push(
      MaterialPageRoute<Product>(
        builder: (_) =>
            ProductPickerScreen(title: l10n.specialPricePickProduct),
      ),
    );
    if (product == null || !mounted) return;
    await _change(
      productId: product.id!,
      productName: product.name,
      currencyCode: product.currencyCode,
      baseUnitId: product.unitId,
    );
  }

  Future<void> _edit(CustomerPrice price) => _change(
        productId: price.productId,
        productName: price.productName,
        currencyCode: price.currencyCode,
        // The row's unit is the package's for a package price; the dialog
        // is given that one unit and nothing to choose from.
        baseUnitId: price.unitId,
        fixed: price,
      );

  /// The dialog, the PIN, the write. [fixed] is the price being edited: its
  /// unit is not offered for change (another unit is another price — add
  /// it).
  Future<void> _change({
    required int productId,
    required String productName,
    required String currencyCode,
    required int? baseUnitId,
    CustomerPrice? fixed,
  }) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final container = ProviderScope.containerOf(context, listen: false);
    final pricing = container.read(pricingRepositoryProvider);
    setState(() => _busy = true);
    try {
      final loaded = await runSave(
        context,
        () async {
          final units = {
            for (final unit in await container
                .read(unitRepositoryProvider)
                .list(includeInactive: true))
              unit.id!: unit.nameFor(locale),
          };
          final currencies = await container.read(currenciesProvider.future);
          final packages = fixed == null && featureOn(Feature.packages)
              ? await pricing.packagesOf(productId)
              : const <ProductPackage>[];
          final existing = {
            for (final price in await pricing.customerPrices(_id))
              if (price.productId == productId)
                price.packageId: price.priceMinor,
          };
          return (
            units: units,
            currency:
                currencies.where((c) => c.code == currencyCode).firstOrNull,
            packages: packages,
            existing: existing,
          );
        },
        what: 'special price form',
      );
      if (loaded == null || !mounted) return;
      final baseLabel = loaded.units[baseUnitId] ?? l10n.specialPriceBaseUnit;
      final choice = await showDialog<SpecialPriceChoice>(
        context: context,
        builder: (_) => SpecialPriceDialog(
          productName: productName,
          currency: loaded.currency,
          currencyCode: currencyCode,
          units: [
            (packageId: fixed?.packageId ?? 0, label: baseLabel),
            for (final package in loaded.packages)
              (
                packageId: package.id!,
                label: '${loaded.units[package.unitId] ?? ''} × '
                    '${formatQuantity(package.factorThousandths, locale: locale)}',
              ),
          ],
          existing: loaded.existing,
        ),
      );
      if (choice == null || !mounted) return;
      if (!await requirePinIfSet(context,
          reason: l10n.specialPricePinReason,
          permission: Permission.manageCustomers)) {
        return;
      }
      if (!mounted) return;
      await _write(
        productId: productId,
        productName: productName,
        currencyCode: currencyCode,
        packageId: choice.packageId,
        priceMinor: choice.priceMinor,
        oldPriceMinor: loaded.existing[choice.packageId],
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(CustomerPrice price) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const ValueKey('special-price-remove-dialog'),
        scrollable: true,
        title: Text(l10n.specialPriceRemove),
        content: Text(l10n.specialPriceRemoveMessage(price.productName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('special-price-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!await requirePinIfSet(context, reason: l10n.specialPricePinReason, permission: Permission.manageCustomers)) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await _write(
        productId: price.productId,
        productName: price.productName,
        currencyCode: price.currencyCode,
        packageId: price.packageId,
        priceMinor: null,
        oldPriceMinor: price.priceMinor,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The price and its audit line, both or neither. [priceMinor] null
  /// removes the price.
  Future<void> _write({
    required int productId,
    required String productName,
    required String currencyCode,
    required int packageId,
    required int? priceMinor,
    required int? oldPriceMinor,
  }) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final database = container.read(databaseProvider).db;
    final customers = container.read(customerRepositoryProvider);
    final done = await runSave(
      context,
      () async {
        // The name the log line carries, as it is now.
        final customer = await customers.getById(_id);
        await database.transaction((txn) async {
          await PricingRepository(txn).setCustomerPrice(
            customerId: _id,
            productId: productId,
            packageId: packageId,
            priceMinor: priceMinor,
          );
          await AuditRepository(txn).log(
            priceMinor == null
                ? AuditAction.customerPriceRemove
                : AuditAction.customerPriceSet,
            productId: productId,
            productName: productName,
            entityType: 'customer',
            entityId: _id,
            details: {
              'customer': customer?.name,
              'package_id': packageId == 0 ? null : packageId,
              'price': priceMinor,
              'old_price': oldPriceMinor,
              'currency': currencyCode,
            },
          );
        });
        return true;
      },
      what: 'special price',
    );
    if (done != true) return;
    container
      ..invalidate(customerPricesProvider(_id))
      ..invalidate(auditLogProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final customer = ref.watch(customerProvider(_id)).value;
    final prices = ref.watch(customerPricesProvider(_id));
    final currencies =
        ref.watch(currenciesProvider).value ?? const <Currency>[];
    final units = {
      for (final unit in ref.watch(unitsProvider).value ?? const [])
        unit.id: unit.nameFor(locale),
    };
    final retail = ref.watch(priceLevelsProvider).value?[retailLevelId];

    String money(CustomerPrice price) {
      final currency =
          currencies.where((c) => c.code == price.currencyCode).firstOrNull;
      return formatMinor(
        price.priceMinor,
        decimals: currency?.decimalPlaces ?? 0,
        locale: locale,
        symbol: currency == null || currency.symbol.isEmpty
            ? price.currencyCode
            : currency.symbol,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          customer == null
              ? l10n.specialPricesTitle
              : '${l10n.specialPricesTitle} · ${customer.name}',
        ),
      ),
      // A customer's special prices are the main device's on a client of
      // a shop: listed under the banner, nothing to add, change or remove.
      body: HubOnlyBody(
        child: prices.when(
        // A change re-reads the list: keep the page, not a spinner.
        skipLoadingOnReload: true,
        skipLoadingOnRefresh: true,
        loading: () => const SizedBox.shrink(),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (list) => ListView(
          key: const ValueKey('special-prices-list'),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                l10n.specialPricesPrecedence(
                  retail?.nameFor(locale) ?? l10n.productPrice,
                ),
                key: const ValueKey('special-prices-precedence'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('special-price-add'),
                  onPressed: _busy || DeviceGate.isClient ? null : _add,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.specialPriceAdd),
                ),
              ),
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l10n.specialPricesEmpty,
                  key: const ValueKey('special-prices-empty'),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            for (final price in list) ...[
              ListTile(
                key: ValueKey(
                  'special-price-${price.productId}-${price.packageId}',
                ),
                title: Text(
                  price.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    units[price.unitId] ?? l10n.specialPriceBaseUnit,
                    money(price),
                    if (!price.productActive) l10n.inactiveBadge,
                  ].join(' · '),
                ),
                trailing: IconButton(
                  key: ValueKey(
                    'special-price-remove-${price.productId}-${price.packageId}',
                  ),
                  tooltip: l10n.specialPriceRemove,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy || DeviceGate.isClient
                      ? null
                      : () => _remove(price),
                ),
                onTap: _busy || DeviceGate.isClient ? null : () => _edit(price),
              ),
              const Divider(height: 1),
            ],
          ],
        ),
        ),
      ),
    );
  }
}

/// "Special price": the unit (the product's own, or one of its packages —
/// offered only when there is more than one to choose from) and the price in
/// the product's currency. Pops a [SpecialPriceChoice], or nothing.
///
/// Owns its controller for its whole life.
class SpecialPriceDialog extends StatefulWidget {
  const SpecialPriceDialog({
    super.key,
    required this.productName,
    required this.currency,
    required this.currencyCode,
    required this.units,
    this.existing = const {},
  });

  final String productName;

  /// Null when the product's currency is not in the list any more: the
  /// price is then a whole number in [currencyCode].
  final Currency? currency;
  final String currencyCode;

  /// The units to choose from, the first one selected. Never empty.
  final List<SpecialPriceUnit> units;

  /// The special prices this customer already has for this product, by
  /// package id (0 = the base unit): the field starts with the one of the
  /// selected unit.
  final Map<int, int> existing;

  @override
  State<SpecialPriceDialog> createState() => _SpecialPriceDialogState();
}

class _SpecialPriceDialogState extends State<SpecialPriceDialog> {
  final _formKey = GlobalKey<FormState>();
  late int _packageId = widget.units.first.packageId;
  late final TextEditingController _price =
      TextEditingController(text: _textOf(_packageId));

  int get _decimals => widget.currency?.decimalPlaces ?? 0;

  String _textOf(int packageId) {
    final minor = widget.existing[packageId];
    return minor == null ? '' : minorToInputText(minor, decimals: _decimals);
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final minor = parseAmountMinor(_price.text, decimals: _decimals);
    if (minor == null) return; // the validator already said so
    Navigator.of(context).pop((packageId: _packageId, priceMinor: minor));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currency = widget.currency;
    return AlertDialog(
      key: const ValueKey('special-price-dialog'),
      scrollable: true,
      title: Text(l10n.specialPriceDialogTitle),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.productName,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 12),
            if (widget.units.length > 1)
              DropdownButtonFormField<int>(
                key: const ValueKey('special-price-unit-field'),
                initialValue: _packageId,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: l10n.specialPriceUnitLabel),
                items: [
                  for (final unit in widget.units)
                    DropdownMenuItem<int>(
                      key: ValueKey('special-price-unit-${unit.packageId}'),
                      value: unit.packageId,
                      child: Text(
                        unit.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == null || value == _packageId) return;
                  setState(() {
                    _packageId = value;
                    // The price this customer already has for that unit,
                    // or an empty field.
                    _price.text = _textOf(value);
                  });
                },
              )
            else
              Text(
                widget.units.first.label,
                key: const ValueKey('special-price-unit'),
              ),
            const SizedBox(height: 12),
            SelectAllOnFocus(
              controller: _price,
              child: TextFormField(
                key: const ValueKey('special-price-field'),
                controller: _price,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: l10n.productPrice,
                  suffixText: currency == null || currency.symbol.isEmpty
                      ? widget.currencyCode
                      : currency.symbol,
                ),
                validator: (v) {
                  final text = v?.trim() ?? '';
                  if (text.isEmpty) return l10n.fieldRequired;
                  final minor = parseAmountMinor(text, decimals: _decimals);
                  // A special price of nothing is not a price: remove it
                  // instead.
                  return minor == null || minor <= 0
                      ? l10n.invalidNumber
                      : null;
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('special-price-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
