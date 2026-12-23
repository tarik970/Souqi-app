import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart' show packageCostMinorOf;
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/authorize.dart';
import '../vouchers/code_scan_screen.dart';
import 'correct_cost.dart';
import 'cost_providers.dart';

/// Whether two barcodes are one code: any stored form of the one is a
/// stored form of the other (the one barcode normalizer — a UPC-A and its
/// EAN-13 are the same thing to sell).
bool sameBarcode(String a, String b) {
  final keys = barcodeLookupKeys(b);
  return barcodeLookupKeys(a).any(keys.contains);
}

/// A price of [currency] as the forms show it: "1,200 ل.س".
String formatPackagePrice(int minor, Currency currency, String locale) =>
    formatMinor(
      minor,
      decimals: currency.decimalPlaces,
      locale: locale,
      symbol: currency.symbol.isEmpty ? currency.code : currency.symbol,
    );

/// The line that says what a package is: "1 كرتونة = 12 قطعة، السعر 1,200".
/// Without [price] (no price known yet) it stops at the quantity.
String packageExampleText(
  AppLocalizations l10n,
  String locale, {
  required String unitName,
  required int factorThousandths,
  required String baseUnitName,
  String? price,
}) {
  final example = l10n.packageExample(
    formatQuantity(1000, locale: locale),
    unitName,
    formatQuantity(factorThousandths, locale: locale),
    baseUnitName,
  );
  return price == null
      ? example
      : l10n.packageExampleWithPrice(example, price);
}

/// One package of a product, added or edited from the product form: the
/// unit it is named after (one of the shop's units, or a new one), how many
/// base units it holds, its own barcode, and its price — the unit price ×
/// the quantity (optionally rounded to the currency's step) or a price of
/// its own, and optionally a price of its own at each level above Retail.
///
/// Pops with the [ProductPackage]; nothing is written here — the product
/// form saves the product, its level prices and its packages together.
/// (A NEW unit typed here is the one thing saved at once: it is a unit of
/// the shop like any other.)
class PackageEditScreen extends ConsumerStatefulWidget {
  const PackageEditScreen({
    super.key,
    this.package,
    this.productId,
    required this.baseUnitId,
    this.takenUnitIds = const {},
    this.otherBarcodes = const [],
    required this.currency,
    this.retailMinor,
    this.baseLevelPrices = const {},
    this.levels = const [],
    this.costCurrency,
    this.baseCostMinor,
    this.averageCurrency,
    this.productName = '',
  });

  /// THE AVERAGE COST (app 2.0.5): its currency, when the saved product
  /// [productId] has one and it may be seen — the package costs the average ×
  /// what it holds, and is corrected from here ([correctCost]). Null = none.
  final Currency? averageCurrency;
  final String productName;

  /// COST (app 1.2.0): the product's COST currency — a package's own cost
  /// is in it. Null = the cost is not shown here (the profit feature is off,
  /// or the owner's PIN hides it): the package keeps the cost it has.
  final Currency? costCurrency;

  /// The cost of one base unit as typed in the product form; null when it
  /// is unknown. A package without a cost of its own costs this × its
  /// quantity.
  final int? baseCostMinor;

  /// Null when adding a package.
  final ProductPackage? package;

  /// The product being edited; null while it is new.
  final int? productId;

  /// The product's own unit: what the package is counted in.
  final int baseUnitId;

  /// The units of the product's OTHER packages.
  final Set<int> takenUnitIds;

  /// The barcodes typed in the form for the product itself and for its
  /// other packages.
  final List<String> otherBarcodes;

  /// The product's currency.
  final Currency currency;

  /// The Retail price typed in the product form; null when it is not a
  /// price (yet).
  final int? retailMinor;

  /// The base unit's own prices at the levels above Retail, as typed.
  final Map<int, int> baseLevelPrices;

  /// The levels a price can be given for, Retail first — Retail alone while
  /// price levels are off.
  final List<PriceLevel> levels;

  @override
  ConsumerState<PackageEditScreen> createState() => _PackageEditScreenState();
}

class _PackageEditScreenState extends ConsumerState<PackageEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _factor;
  late final TextEditingController _barcode;
  late final TextEditingController _price;
  late final TextEditingController _cost;
  late final Map<int, TextEditingController> _levelPrices;

  int? _unitId;

  /// Counts the times the unit was set from outside the dropdown (a new
  /// unit): the field only reads its value when it is created.
  int _unitEpoch = 0;
  late bool _ownPrice;
  late bool _round;
  String? _unitError;
  String? _barcodeError;
  bool _busy = false;

  Currency get _currency => widget.currency;

  int get _decimals => _currency.decimalPlaces;

  @override
  void initState() {
    super.initState();
    final package = widget.package;
    _unitId = package?.unitId;
    _factor = TextEditingController(
      text: package == null
          ? ''
          : quantityToInputText(package.factorThousandths),
    );
    _barcode = TextEditingController(text: package?.barcode ?? '');
    final own = package?.priceMinor;
    _ownPrice = own != null;
    _round = package?.roundPrice ?? false;
    _price = TextEditingController(
      text: own == null ? '' : minorToInputText(own, decimals: _decimals),
    );
    final ownCost = widget.costCurrency == null ? null : package?.costMinor;
    _cost = TextEditingController(
      text: ownCost == null
          ? ''
          : minorToInputText(
              ownCost,
              decimals: widget.costCurrency!.decimalPlaces,
            ),
    );
    _levelPrices = {
      for (final level in widget.levels)
        if (!level.isRetail)
          level.id: TextEditingController(
            text: package?.levelPrices[level.id] == null
                ? ''
                : minorToInputText(
                    package!.levelPrices[level.id]!,
                    decimals: _decimals,
                  ),
          ),
    };
  }

  @override
  void dispose() {
    _factor.dispose();
    _barcode.dispose();
    _price.dispose();
    _cost.dispose();
    for (final controller in _levelPrices.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// The factor as typed: thousandths above zero, or null.
  int? get _factorThousandths {
    final value = parseQuantityThousandths(_factor.text);
    return value == null || value <= 0 ? null : value;
  }

  int? get _ownPriceMinor =>
      _ownPrice ? parseAmountMinor(_price.text, decimals: _decimals) : null;

  /// What the package costs at [levelId] as the form stands, without a
  /// price of its own at that level — through the ONE price resolver, so
  /// the hint is what the sale will charge. Null while that cannot be said
  /// (no factor yet, no price to work from).
  int? _priceAt(int levelId) {
    final factor = _factorThousandths;
    if (factor == null) return null;
    final own = _ownPriceMinor;
    if (_ownPrice ? own == null : widget.retailMinor == null) return null;
    return resolvePrice(
      pricing: ProductPricing(
        productId: 0,
        retailMinor: widget.retailMinor ?? 0,
        currencyCode: _currency.code,
        roundStepMinor: _currency.priceRoundMinor,
        levelPrices: widget.baseLevelPrices,
        packages: [
          ProductPackage(
            id: 1,
            productId: 0,
            unitId: 0,
            factorThousandths: factor,
            priceMinor: own,
            roundPrice: !_ownPrice && _round,
          ),
        ],
      ),
      levels: {for (final level in widget.levels) level.id: level},
      levelId: levelId,
      packageId: 1,
    ).priceMinor;
  }

  Future<void> _scan() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    setState(() {
      _barcode.text = scanned;
      _barcodeError = null;
    });
  }

  /// "New unit": a name typed here becomes a unit of the shop — or, when the
  /// shop already has a unit of that name, that unit is chosen.
  Future<void> _newUnit() async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final repository = container.read(unitRepositoryProvider);
    // A new unit is written at once (app 1.3.0: "manage products").
    if (!await authorize(context, Permission.manageProducts)) return;
    if (!mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const PackageUnitNameDialog(),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final wanted = normalizeName(name);
    final id = await runSave<int>(
      context,
      () async {
        for (final unit in await repository.list()) {
          if (normalizeName(unit.nameAr) == wanted ||
              normalizeName(unit.nameEn) == wanted) {
            return unit.id!;
          }
        }
        return repository.insertCustom(name);
      },
      what: 'package unit',
    );
    if (id == null) return;
    container.invalidate(unitsProvider);
    // The dropdown may only be given a unit that is in its list.
    await container.read(unitsProvider.future);
    if (!mounted) return;
    if (id == widget.baseUnitId || widget.takenUnitIds.contains(id)) {
      setState(() => _unitError = l10n.packageUnitTaken);
      return;
    }
    setState(() {
      _unitId = id;
      _unitEpoch++;
      _unitError = null;
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _unitError = null;
      _barcodeError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    final unitId = _unitId;
    final factor = _factorThousandths;
    if (unitId == null || factor == null) return; // the validators said so
    final own = _ownPriceMinor;
    if (_ownPrice && own == null) return;

    final barcode = ProductRepository.normalizeBarcode(_barcode.text);
    if (barcode != null) {
      // One barcode, one thing to sell: not the product's own, not another
      // package's (as the form stands), not another product's.
      if (widget.otherBarcodes.any((other) => sameBarcode(other, barcode))) {
        setState(() => _barcodeError = l10n.packageBarcodeSameProduct);
        return;
      }
      final products = ref.read(productRepositoryProvider);
      final navigator = Navigator.of(context);
      setState(() => _busy = true);
      final owner = await runSave<_Owner>(
        context,
        () async => _Owner(
          await products.barcodeOwner(barcode, excludeId: widget.productId),
        ),
        what: 'package barcode check',
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (owner == null) return;
      final product = owner.product;
      // This product's own packages as they are STORED do not count: the
      // form above is what will be saved.
      if (product != null &&
          (widget.productId == null || product.id != widget.productId)) {
        setState(
          () => _barcodeError = product.isActive
              ? l10n.packageBarcodeTaken(product.name)
              : l10n.fixBarcodeOfInactive(product.name),
        );
        return;
      }
      navigator.pop(_result(unitId, factor, barcode, own));
      return;
    }
    Navigator.of(context).pop(_result(unitId, factor, null, own));
  }

  ProductPackage _result(int unitId, int factor, String? barcode, int? own) =>
      ProductPackage(
        id: widget.package?.id,
        productId: widget.productId ?? 0,
        unitId: unitId,
        factorThousandths: factor,
        barcode: barcode,
        priceMinor: own,
        roundPrice: !_ownPrice && _round,
        sortOrder: widget.package?.sortOrder ?? 0,
        // Shown: what the field holds (empty = the product's cost × the
        // quantity). Not shown: the cost it had.
        costMinor: widget.costCurrency == null
            ? widget.package?.costMinor
            : _cost.text.trim().isEmpty
                ? null
                : parseAmountMinor(
                    _cost.text,
                    decimals: widget.costCurrency!.decimalPlaces,
                  ),
        levelPrices: {
          for (final MapEntry(key: levelId, value: controller)
              in _levelPrices.entries)
            if (controller.text.trim().isNotEmpty)
              levelId: parseAmountMinor(controller.text, decimals: _decimals)!,
        },
      );

  /// What the package costs by the product's average, and "Correct the cost"
  /// for the whole package.
  Widget _averageCost(
    AppLocalizations l10n,
    String locale,
    Currency currency,
    int factor,
    String unitName,
  ) {
    final productId = widget.productId;
    if (productId == null) return const SizedBox.shrink();
    final average = ref
        .watch(productCostProvider((productId: productId, packageId: null)))
        .value
        ?.averageE6;
    if (average == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            key: const ValueKey('package-average-cost'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${l10n.costPackageLabel}: ${formatPackagePrice(
                packageCostMinorOf(average, factorThousandths: factor),
                currency,
                locale,
              )}',
            ),
            subtitle: Text(l10n.costPackageAverage),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('package-correct-cost'),
              onPressed: () => correctCost(
                context,
                productId: productId,
                name: widget.productName,
                package: (name: unitName, factorThousandths: factor),
              ),
              child: Text(l10n.costCorrect),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final units = ref.watch(unitsProvider).value ?? const <Unit>[];
    final choices = [
      for (final unit in units)
        if (unit.id != widget.baseUnitId &&
            !widget.takenUnitIds.contains(unit.id))
          unit,
    ];
    String unitName(int? id) {
      for (final unit in units) {
        if (unit.id == id) return unit.nameFor(locale);
      }
      return '';
    }

    final baseUnitName = unitName(widget.baseUnitId);
    final selected = choices.any((unit) => unit.id == _unitId) ? _unitId : null;
    final factor = _factorThousandths;
    final retailPrice = _priceAt(retailLevelId);
    final step = _currency.priceRoundMinor;
    final retailName = widget.levels.isEmpty
        ? ''
        : widget.levels.first.nameFor(locale);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.packageEditTitle)),
      body: AbsorbPointer(
        absorbing: _busy,
        child: Form(
          key: _formKey,
          child: ListView(
            key: const ValueKey('package-form'),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: KeyedSubtree(
                      key: const ValueKey('package-unit'),
                      child: DropdownButtonFormField<int>(
                        key: ValueKey(_unitEpoch),
                        initialValue: selected,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: l10n.packageUnitLabel,
                          errorText: _unitError,
                          errorMaxLines: 3,
                        ),
                        items: [
                          for (final unit in choices)
                            DropdownMenuItem(
                              value: unit.id,
                              child: Text(
                                unit.nameFor(locale),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _unitId = v;
                          _unitError = null;
                        }),
                        validator: (v) => v == null ? l10n.fieldRequired : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: IconButton(
                      key: const ValueKey('package-unit-new'),
                      // (Units are the main device's: on a client of a
                      // shop a package takes one of the units there are.)
                      tooltip: DeviceGate.isClient
                          ? l10n.hubOnlyBanner
                          : l10n.packageUnitNew,
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: DeviceGate.isClient ? null : _newUnit,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectAllOnFocus(
                controller: _factor,
                child: TextFormField(
                  key: const ValueKey('package-factor'),
                  controller: _factor,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l10n.packageFactorLabel(baseUnitName),
                    errorMaxLines: 3,
                  ),
                  validator: (v) {
                    final value = parseQuantityThousandths(v ?? '');
                    return value == null || value <= 0
                        ? l10n.packageFactorInvalid
                        : null;
                  },
                ),
              ),
              if (selected != null && factor != null) ...[
                const SizedBox(height: 12),
                // What the seller is setting up, in one line, as it is
                // typed: "1 كرتونة = 12 قطعة، السعر 1,200".
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    packageExampleText(
                      l10n,
                      locale,
                      unitName: unitName(selected),
                      factorThousandths: factor,
                      baseUnitName: baseUnitName,
                      price: retailPrice == null
                          ? null
                          : formatPackagePrice(retailPrice, _currency, locale),
                    ),
                    key: const ValueKey('package-example'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
              if (featureOn(Feature.barcode)) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const ValueKey('package-barcode'),
                  controller: _barcode,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) {
                    if (_barcodeError != null) {
                      setState(() => _barcodeError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: l10n.packageBarcodeLabel,
                    errorText: _barcodeError,
                    errorMaxLines: 3,
                    suffixIcon: IconButton(
                      key: const ValueKey('package-barcode-scan'),
                      tooltip: l10n.scanBarcodeTitle,
                      icon: const Icon(Icons.qr_code_scanner),
                      onPressed: _scan,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(l10n.packagePriceTitle, style: theme.textTheme.titleSmall),
              RadioGroup<bool>(
                groupValue: _ownPrice,
                onChanged: (v) {
                  if (v != null) setState(() => _ownPrice = v);
                },
                child: Column(
                  children: [
                    RadioListTile<bool>(
                      key: const ValueKey('package-price-computed'),
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: Text(l10n.packagePriceComputed),
                    ),
                    RadioListTile<bool>(
                      key: const ValueKey('package-price-own'),
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text(l10n.packagePriceOwn),
                    ),
                  ],
                ),
              ),
              if (_ownPrice)
                SelectAllOnFocus(
                  controller: _price,
                  child: TextFormField(
                    key: const ValueKey('package-price'),
                    controller: _price,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: retailName.isEmpty
                          ? l10n.productPrice
                          : l10n.priceLevelPriceLabel(retailName),
                    ),
                    validator: (v) => _ownPrice &&
                            parseAmountMinor(v ?? '', decimals: _decimals) ==
                                null
                        ? l10n.invalidPrice
                        : null,
                  ),
                )
              else
                CheckboxListTile(
                  key: const ValueKey('package-round'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: step > 1 && _round,
                  // Nothing to round to while the currency has no step.
                  onChanged: step > 1
                      ? (v) => setState(() => _round = v ?? false)
                      : null,
                  title: Text(l10n.packageRoundPrice),
                  subtitle: Text(
                    step > 1
                        ? l10n.bulkRoundNearest(
                            formatMinor(
                              step,
                              decimals: _decimals,
                              locale: locale,
                            ),
                          )
                        : l10n.packageRoundNoStep(_currency.code),
                  ),
                ),
              for (final level in widget.levels)
                if (!level.isRetail) ...[
                  const SizedBox(height: 12),
                  SelectAllOnFocus(
                    controller: _levelPrices[level.id]!,
                    child: TextFormField(
                      key: ValueKey('package-level-price-${level.id}'),
                      controller: _levelPrices[level.id],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            l10n.priceLevelPriceLabel(level.nameFor(locale)),
                        helperText: switch (_priceAt(level.id)) {
                          null => null,
                          final price => l10n.priceLevelEmptyFallback(
                              formatPackagePrice(price, _currency, locale),
                            ),
                        },
                        helperMaxLines: 3,
                      ),
                      validator: (v) => (v ?? '').trim().isNotEmpty &&
                              parseAmountMinor(v!, decimals: _decimals) == null
                          ? l10n.invalidPrice
                          : null,
                    ),
                  ),
                ],
              if (widget.costCurrency case final costCurrency?) ...[
                const SizedBox(height: 16),
                SelectAllOnFocus(
                  controller: _cost,
                  child: TextFormField(
                    key: const ValueKey('package-cost'),
                    controller: _cost,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: l10n.costPackageLabel,
                      // What the package costs when this is left empty: the
                      // product's cost × the quantity — when both are known.
                      helperText: widget.baseCostMinor == null || factor == null
                          ? l10n.costPackageHelper(costCurrency.code)
                          : l10n.costPackageEmptyFallback(
                              formatPackagePrice(
                                packagePriceFromBase(
                                  widget.baseCostMinor!,
                                  factor,
                                ),
                                costCurrency,
                                locale,
                              ),
                            ),
                      helperMaxLines: 3,
                      errorMaxLines: 3,
                    ),
                    validator: (v) => (v ?? '').trim().isNotEmpty &&
                            parseAmountMinor(
                                  v!,
                                  decimals: costCurrency.decimalPlaces,
                                ) ==
                                null
                        ? l10n.costInvalid
                        : null,
                  ),
                ),
              ],
              if (widget.averageCurrency case final currency?)
                if (factor != null)
                  _averageCost(l10n, locale, currency, factor, unitName(_unitId)),
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('package-done'),
                onPressed: _busy ? null : _submit,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(l10n.done),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The answer of the barcode check, boxed: "nobody has it" is an answer
/// too, and `runSave` keeps null for "the check itself failed".
class _Owner {
  const _Owner(this.product);

  final Product? product;
}

/// Asks for the name of a new unit ("كرتونة"). Pops with the trimmed name,
/// or with nothing when cancelled. Owns its text controller: it must
/// outlive the dialog's exit animation, so it is disposed with the dialog,
/// not by the caller.
class PackageUnitNameDialog extends StatefulWidget {
  const PackageUnitNameDialog({super.key});

  @override
  State<PackageUnitNameDialog> createState() => _PackageUnitNameDialogState();
}

class _PackageUnitNameDialogState extends State<PackageUnitNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('package-unit-dialog'),
      scrollable: true,
      title: Text(l10n.packageUnitNew),
      content: TextField(
        key: const ValueKey('package-unit-name'),
        controller: _controller,
        autofocus: true,
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(labelText: l10n.unitName),
      ),
      actions: [
        TextButton(
          key: const ValueKey('package-unit-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('package-unit-save'),
          onPressed: _submit,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
