import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/hub_only_notice.dart';
import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/numeric_input.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../users/authorize.dart';
import '../../data/repositories/pricing_repository.dart';
import '../../data/repositories/product_repository.dart';
import '../pricing/price_levels_screen.dart';
import '../security/admin_lock.dart';
import '../stock/stock_dialogs.dart';
import '../stock/stock_product_screen.dart';
import '../stock/stock_providers.dart';
import '../stock/stock_text.dart';
import '../users/user_session.dart';
import '../vouchers/code_scan_screen.dart';
import '../vouchers/product_stock_screen.dart';
import '../vouchers/voucher_providers.dart';
import 'correct_cost.dart';
import 'cost_providers.dart';
import 'package_edit_screen.dart';
import 'product_enable.dart';
import 'product_groups.dart';
import 'products_providers.dart';
import '../../domain/models/tax.dart';
import '../invoice/invoice_providers.dart';
import '../invoice/invoice_text.dart';

enum _PackageAction { up, down, remove }

/// Adds or edits a product.
///
/// WHOLESALE (app version 1.1.0) — both parts appear only while their
/// feature is on, and with both off the form is what it always was:
///
/// - PRICE LEVELS: under the price (which IS the Retail price), one optional
///   price for each active level above Retail. Left empty, the product
///   sells at that level by the level's rule or at the Retail price — the
///   field says which, and how much.
/// - PACKAGES (GOODS only): up to four packages — add, edit, reorder,
///   remove — each a unit, a quantity of base units, its own barcode and
///   price.
///
/// COST (app version 1.2.0) — only while the profit feature is on: under the
/// price, what one unit costs the shop, in any currency, optional. Empty =
/// "cost unknown" (NULL, never zero). With "PIN to open settings, archive
/// and statistics" on, the cost is the owner's: it is hidden until that PIN
/// session is unlocked, and a save by someone who never saw it leaves it
/// exactly as it was. With the feature off the form does not show it and
/// every save carries it through untouched.
///
/// Save writes the product, its level prices and its packages in ONE
/// transaction (`ProductCatalogRepository.saveProduct`).
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({
    super.key,
    this.product,
    this.newName,
    this.newBarcode,
  });

  /// Null when adding a new product.
  final Product? product;

  /// What a new product starts with: the name and the barcode somebody has
  /// just given for an unknown barcode (counting the stock).
  final String? newName;
  final String? newBarcode;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _barcode;
  late final TextEditingController _price;
  late final TextEditingController _threshold;
  final TextEditingController _cost = TextEditingController();

  /// The cost currency chosen here; null = as stored, else the price's.
  String? _costCurrencyCode;

  /// The stored cost was put into its field (once, when first shown).
  bool _costPrefilled = false;

  /// The cost field was shown at least once: from then on what it holds is
  /// what is saved. Until then the stored cost is carried through.
  bool _costRevealed = false;

  /// The product has an AVERAGE COST (app 2.0.1): there is no cost to type,
  /// and Save leaves it alone.
  bool _hasAverage = false;

  /// The group it is in; null = none.
  int? _groupId;

  bool get _profitOn => featureOn(Feature.profit);

  late ProductKind _kind;
  int? _unitId;
  String? _currencyCode; // null until currencies load (then base)
  late bool _favorite;

  /// The product's own tax rate in basis points; null = the shop's default
  /// rate. Only shown, and only changed, while the tax display is on.
  int? _taxRateBp;
  late bool _requiresAccount;
  late bool _codeStock;
  late bool _active;
  String? _nameError;
  String? _codeError;
  String? _barcodeError;

  /// The switched-off product the typed barcode belongs to: offered back
  /// under the field (app 1.4.6).
  Product? _barcodeOwnerOff;
  String? _unitError;
  bool _saving = false;

  // ---- Wholesale: level prices and packages -------------------------------

  /// The price field of each level above Retail, made when the level is
  /// first shown.
  final Map<int, TextEditingController> _levelPrices = {};

  /// The product's own prices at the levels above Retail, as stored when
  /// the form opened (they prefill the fields).
  Map<int, int> _storedLevelPrices = const {};

  /// The packages as the form stands, in their order.
  List<ProductPackage> _packages = [];

  /// False while an existing product's level prices and packages are still
  /// being read: saving before that would wipe them.
  bool _extrasLoaded = true;
  Object? _extrasError;
  StackTrace? _extrasStack;

  // ---- Stock (app 2.0.0) ----------------------------------------------------

  /// The product's own answer to "keep its stock", as stored; null = by its
  /// kind.
  bool? _storedTracking;

  /// The switch as it was moved here; null = not touched.
  bool? _tracking;

  /// What a product of this kind does when nobody said otherwise: goods are
  /// counted, services are not.
  bool get _trackedByKind => _kind == ProductKind.goods;

  bool get _tracked => _tracking ?? _storedTracking ?? _trackedByKind;

  /// Card products have their own stock: the codes.
  bool get _showsTracking =>
      featureOn(Feature.inventory) && !(_offersCodeStock && _codeStock);

  Future<void> _loadTracking(int productId) async {
    try {
      final stored =
          await ref.read(stockRepositoryProvider).trackingOf(productId);
      if (mounted) setState(() => _storedTracking = stored);
    } on Object {
      // The switch then shows what its kind does, and nothing is written
      // unless it is moved.
    }
  }

  bool get _levelsOn => featureOn(Feature.priceLevels);

  bool get _packagesOn => featureOn(Feature.packages);

  /// Packages are for GOODS.
  bool get _showsPackages => _packagesOn && _kind == ProductKind.goods;

  Product? get _initial => widget.product;

  Future<void> _loadExtras(int productId) async {
    final pricing = ref.read(pricingRepositoryProvider);
    try {
      final levelPrices = _levelsOn
          ? await pricing.levelPricesOf(productId)
          : const <int, int>{};
      final packages = _packagesOn
          ? await pricing.packagesOf(productId)
          : const <ProductPackage>[];
      if (!mounted) return;
      setState(() {
        _storedLevelPrices = levelPrices;
        _packages = [...packages];
        _extrasLoaded = true;
      });
    } on Object catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _extrasError = error;
        _extrasStack = stack;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final p = _initial;
    final id = p?.id;
    if (id != null && (_levelsOn || _packagesOn)) {
      _extrasLoaded = false;
      _loadExtras(id);
    }
    if (id != null && featureOn(Feature.inventory)) _loadTracking(id);
    _name = TextEditingController(text: p?.name ?? widget.newName ?? '');
    _code = TextEditingController(text: p?.code ?? '');
    _barcode = TextEditingController(
      text: p?.barcode ?? widget.newBarcode ?? '',
    );
    _price = TextEditingController();
    _threshold = TextEditingController(
      text: p?.lowStockThreshold == null ? '' : '${p!.lowStockThreshold}',
    );
    _kind = p?.kind ?? ProductKind.goods;
    _unitId = p?.unitId;
    _currencyCode = p?.currencyCode;
    _costCurrencyCode = p?.costCurrencyCode;
    _favorite = p?.isFavorite ?? false;
    _groupId = p?.groupId;
    _taxRateBp = p?.taxRateBp;
    _requiresAccount = p?.requiresAccount ?? false;
    _codeStock = p?.soldFromCodeStock ?? false;
    _active = p?.isActive ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _barcode.dispose();
    _price.dispose();
    _threshold.dispose();
    _cost.dispose();
    for (final controller in _levelPrices.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Whether anything but a PRICE was changed on the product being edited
  /// (app 1.4.5: its details are "edit products", its prices "change
  /// product prices"). The packages are edited on their own page, behind
  /// "edit products" there.
  bool _detailsChanged(Product p) =>
      _name.text.trim() != p.name.trim() ||
      _code.text.trim() != (p.code ?? '') ||
      _barcode.text.trim() != (p.barcode ?? '') ||
      _threshold.text.trim() !=
          (p.lowStockThreshold == null ? '' : '${p.lowStockThreshold}') ||
      _kind != p.kind ||
      (_unitId != p.unitId && p.unitId != null) ||
      _favorite != p.isFavorite ||
      _taxRateBp != p.taxRateBp ||
      _requiresAccount != p.requiresAccount ||
      _codeStock != p.soldFromCodeStock ||
      _tracking != null ||
      _groupId != p.groupId ||
      _active != p.isActive;

  /// Whether a price of the product being edited was changed: its price,
  /// the currency it is priced in, or the price of a level.
  bool _pricesChanged(Product p, int priceMinor, Currency currency) {
    if (priceMinor != p.priceMinor || currency.code != p.currencyCode) {
      return true;
    }
    for (final MapEntry(key: levelId, value: controller)
        in _levelPrices.entries) {
      final typed = parseAmountMinor(
        controller.text,
        decimals: currency.decimalPlaces,
      );
      if (typed != _storedLevelPrices[levelId]) return true;
    }
    return false;
  }

  /// "Sold from code stock" is offered for SERVICE/CARD products only, and
  /// only while the feature is on.
  bool get _offersCodeStock =>
      featureOn(Feature.vouchers) && _kind == ProductKind.service;

  /// The threshold field: empty = no warning. Null when it is not a whole
  /// number of cards.
  static (bool ok, int? value) _parseThreshold(String text) {
    final trimmed = normalizeDigits(text.trim());
    if (trimmed.isEmpty) return (true, null);
    final value = int.tryParse(trimmed);
    if (value == null || value < 0) return (false, null);
    return (true, value);
  }

  Future<void> _scanBarcode() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    setState(() {
      _barcode.text = scanned;
      _barcodeError = null;
    });
  }

  /// "Restore it": the product the barcode belongs to is on sale again. A
  /// NEW product that was being typed is that product — the form closes.
  Future<void> _restoreOwner(Product owner) async {
    if (!await enableProduct(context, id: owner.id!, name: owner.name)) return;
    if (!mounted) return;
    if (_initial == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _barcodeOwnerOff = null;
      _barcodeError =
          AppLocalizations.of(context).packageBarcodeTaken(owner.name);
    });
  }

  /// "Re-enable" at the top of a switched-off product's page: at once, what
  /// else was typed waits for Save as ever.
  Future<void> _enable() async {
    final product = _initial!;
    if (!await enableProduct(context, id: product.id!, name: product.name)) {
      return;
    }
    if (mounted) setState(() => _active = true);
  }

  Currency? _selectedCurrency(Map<String, Currency> currencies, String base) {
    return currencies[_currencyCode ?? _initial?.currencyCode ?? base];
  }

  /// The price field of [level], made — and prefilled with the product's
  /// stored price at that level — the first time the level is shown.
  TextEditingController _levelController(PriceLevel level, int decimals) =>
      _levelPrices.putIfAbsent(level.id, () {
        final stored = _storedLevelPrices[level.id];
        return TextEditingController(
          text: stored == null
              ? ''
              : minorToInputText(stored, decimals: decimals),
        );
      });

  /// The price typed for [level], in minor units: null when the field is
  /// empty ("no price of its own — fall back") or not a price.
  int? _levelPriceMinor(PriceLevel level, Currency currency) {
    final text = _levelPrices[level.id]?.text ?? '';
    if (text.trim().isEmpty) return null;
    return parseAmountMinor(text, decimals: currency.decimalPlaces);
  }

  /// The base unit's own prices at the levels above Retail, as typed.
  Map<int, int> _typedLevelPrices(List<PriceLevel> levels, Currency currency) =>
      {
        for (final level in levels)
          if (!level.isRetail) level.id: ?_levelPriceMinor(level, currency),
      };

  /// The cost as typed, in minor units of [costCurrency]: null when the
  /// field is empty ("cost unknown") or not an amount.
  int? _typedCostMinor(Currency costCurrency) {
    if (_cost.text.trim().isEmpty) return null;
    return parseAmountMinor(_cost.text, decimals: costCurrency.decimalPlaces);
  }

  Future<void> _editPackage(
    int? index,
    Currency currency,
    List<PriceLevel> levels,
    Currency? costCurrency,
    Currency? averageCurrency,
  ) async {
    final baseUnitId = _unitId;
    if (baseUnitId == null) return;
    final editing = index == null ? null : _packages[index];
    final typedBarcode = ProductRepository.normalizeBarcode(_barcode.text);
    final result = await Navigator.of(context).push(
      MaterialPageRoute<ProductPackage>(
        fullscreenDialog: true,
        builder: (_) => PackageEditScreen(
          package: editing,
          productId: _initial?.id,
          baseUnitId: baseUnitId,
          takenUnitIds: {
            for (final (i, package) in _packages.indexed)
              if (i != index) package.unitId,
          },
          otherBarcodes: [
            ?typedBarcode,
            for (final (i, package) in _packages.indexed)
              if (i != index) ?package.barcode,
          ],
          currency: currency,
          retailMinor: parseAmountMinor(
            _price.text,
            decimals: currency.decimalPlaces,
          ),
          baseLevelPrices: _typedLevelPrices(levels, currency),
          levels: levels,
          // Null = the cost is not shown here: the package keeps its own.
          costCurrency: costCurrency,
          baseCostMinor: costCurrency == null
              ? null
              : _typedCostMinor(costCurrency),
          averageCurrency: averageCurrency,
          productName: _initial?.name ?? '',
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _packages.add(result);
      } else {
        _packages[index] = result;
      }
    });
  }

  void _packageAction(int index, _PackageAction action) => setState(() {
    switch (action) {
      case _PackageAction.up:
        if (index > 0) {
          _packages.insert(index - 1, _packages.removeAt(index));
        }
      case _PackageAction.down:
        if (index < _packages.length - 1) {
          _packages.insert(index + 1, _packages.removeAt(index));
        }
      case _PackageAction.remove:
        _packages.removeAt(index);
    }
  });

  Future<void> _save(
    Currency currency,
    List<PriceLevel> levels,
    Currency costCurrency,
  ) async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _nameError = null;
      _codeError = null;
      _barcodeError = null;
      _barcodeOwnerOff = null;
      _unitError = null;
    });
    if (!_formKey.currentState!.validate()) return;

    final priceMinor = parseAmountMinor(
      _price.text,
      decimals: currency.decimalPlaces,
    );
    if (priceMinor == null) return; // validator already showed the error

    // PERMISSIONS (app 1.3.0; three of them since 1.4.5): a NEW product is
    // "add products"; on an existing one, a changed PRICE is "change
    // product prices" and anything else "edit products". Nothing is asked
    // of a user who may, nor in a shop without users.
    final edited = _initial;
    if (edited == null) {
      if (!await authorize(context, Permission.addProducts)) return;
    } else {
      final pricesChanged = _pricesChanged(edited, priceMinor, currency);
      if (pricesChanged &&
          !await authorize(context, Permission.editPrices)) {
        return;
      }
      if (!mounted) return;
      if ((_detailsChanged(edited) || !pricesChanged) &&
          !await authorize(context, Permission.manageProducts)) {
        return;
      }
    }
    if (!mounted) return;

    // THE COST. Shown (the feature is on and, with the admin PIN, the owner
    // unlocked it): what the field holds — empty is "unknown", never zero.
    // Not shown: exactly what the product had.
    final costShown = _profitOn && _costRevealed && !_hasAverage;
    var costMinor = _initial?.costMinor;
    var costCurrencyCode = _initial?.costCurrencyCode;
    if (costShown) {
      costMinor = _typedCostMinor(costCurrency);
      if (costMinor == null && _cost.text.trim().isNotEmpty) {
        // Not an amount. The field says so when it is on screen; scrolled
        // away it is not validated, and the cost would quietly be dropped.
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('${l10n.costLabel}: ${l10n.costInvalid}')),
          );
        return;
      }
      // The cost currency is the product's AND its packages': it stays
      // while anything is costed in it. (Packages the form does not show
      // are stored as they are, so a currency they may use is kept.)
      final packagesCosted = _showsPackages
          ? _packages.any((package) => package.costMinor != null)
          : _kind == ProductKind.goods && costCurrencyCode != null;
      costCurrencyCode = costMinor != null || packagesCosted
          ? costCurrency.code
          : null;
    }

    // A level price that is not a price. Its field says so when it is on
    // screen; scrolled away it is not validated at all (a list builds only
    // what is near), and saving would quietly drop the price — so it is
    // said here as well.
    for (final level in levels) {
      final text = _levelPrices[level.id]?.text ?? '';
      if (!level.isRetail &&
          text.trim().isNotEmpty &&
          parseAmountMinor(text, decimals: currency.decimalPlaces) == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${l10n.priceLevelPriceLabel(level.nameFor(ref.read(appLocaleProvider).languageCode))}: ${l10n.invalidPrice}',
              ),
            ),
          );
        return;
      }
    }

    // A package is counted in the product's unit: it cannot be that unit.
    if (_showsPackages &&
        _packages.any((package) => package.unitId == _unitId)) {
      setState(() => _unitError = l10n.packageUnitIsBase);
      return;
    }

    // Stored the way it is looked up (Western digits, upper case).
    final code = ProductRepository.normalizeProductCode(_code.text);
    final repo = ref.read(productRepositoryProvider);
    final catalog = ref.read(productCatalogRepositoryProvider);
    // The list is refreshed through the container: the save must show up
    // even if this screen was closed while it ran.
    final container = ProviderScope.containerOf(context, listen: false);
    // One name, one product: "ارز" is the "أرز" that already exists. Only
    // asked when the name is new or changed, so a product the shop already
    // has twice can still be edited (and merged, from the list's menu).
    final initial = _initial;
    if (initial == null ||
        normalizeName(initial.name) != normalizeName(_name.text)) {
      final twin = await repo.findActiveByName(
        _name.text,
        excludeId: initial?.id,
      );
      if (!mounted) return;
      if (twin != null) {
        setState(() => _nameError = l10n.productNameTaken(twin.name));
        return;
      }
    }
    if (code != null && await repo.isCodeTaken(code, excludeId: _initial?.id)) {
      if (!mounted) return;
      setState(() => _codeError = l10n.productCodeTaken);
      return;
    }
    final barcode = ProductRepository.normalizeBarcode(_barcode.text);
    if (barcode != null) {
      // One barcode, one thing to sell: not another product's, not a
      // package's. The packages of THIS product are judged as the form has
      // them when it shows them (they are saved with it), as stored when it
      // does not.
      final owner = await repo.barcodeOwner(barcode, excludeId: _initial?.id);
      if (!mounted) return;
      final own = owner != null && _initial != null && owner.id == _initial!.id;
      final onFormPackage =
          _showsPackages &&
          _packages.any(
            (package) =>
                package.barcode != null &&
                sameBarcode(package.barcode!, barcode),
          );
      if (onFormPackage || (own && !_showsPackages)) {
        setState(() => _barcodeError = l10n.packageBarcodeSameProduct);
        return;
      }
      if (owner != null && !own) {
        // A product the shop deleted (one that was sold is only switched
        // off) or switched off is in no list: named, and offered back.
        setState(() {
          _barcodeError = owner.isActive
              ? l10n.packageBarcodeTaken(owner.name)
              : l10n.fixBarcodeOfInactive(owner.name);
          _barcodeOwnerOff = owner.isActive ? null : owner;
        });
        return;
      }
    }
    if (!mounted) return;

    // A card / service has no packages: saving one that had some removes
    // them, barcodes and prices included. Asked first — whether the form
    // shows them (the packages feature on) or not (they are still stored).
    if (_kind != ProductKind.goods) {
      final initialId = _initial?.id;
      final losing = _packagesOn
          ? _packages.length
          : initialId == null
          ? 0
          : (await ref.read(pricingRepositoryProvider).packagesOf(initialId))
                .length;
      if (!mounted) return;
      if (losing > 0) {
        final remove = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            key: const ValueKey('packages-remove-dialog'),
            title: Text(l10n.packagesRemoveTitle),
            content: Text(
              l10n.packagesRemoveBody(
                formatMinor(
                  losing,
                  decimals: 0,
                  locale: ref.read(appLocaleProvider).languageCode,
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey('packages-remove-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.packagesRemoveConfirm),
              ),
            ],
          ),
        );
        if (!mounted || remove != true) return;
      }
    }

    setState(() => _saving = true);
    final product = Product(
      id: _initial?.id,
      name: _name.text,
      code: code,
      barcode: barcode,
      kind: _kind,
      unitId: _kind == ProductKind.goods ? _unitId : null,
      priceMinor: priceMinor,
      currencyCode: currency.code,
      isFavorite: _favorite,
      isActive: _active,
      requiresAccount: _requiresAccount,
      // With the feature off the form shows neither field and leaves both
      // as they were.
      soldFromCodeStock: featureOn(Feature.vouchers)
          ? _offersCodeStock && _codeStock
          : _initial?.soldFromCodeStock ?? false,
      lowStockThreshold: featureOn(Feature.vouchers)
          ? (_offersCodeStock && _codeStock
                ? _parseThreshold(_threshold.text).$2
                : null)
          : _initial?.lowStockThreshold,
      taxRateBp: _taxRateBp,
      costMinor: costMinor,
      costCurrencyCode: costCurrencyCode,
    );
    // The product, its level prices and its packages: one transaction. What
    // the repository refuses (a barcode taken meanwhile, a unit used twice)
    // is said in the app's language; anything else that goes wrong is the
    // save guard's to report.
    Object? refused;
    final groupId = _groupId;
    final groupChanged =
        featureOn(Feature.inventory) && groupId != _initial?.groupId;
    final tracking = _showsTracking ? _tracking : null;
    final trackingByKind = _trackedByKind;
    final saved = await runSave<bool>(context, () async {
      try {
        final id = await catalog.saveProduct(
          product,
          // Only what the form showed is written: with a feature off its
          // tables are left exactly as they are.
          levelPrices: _levelsOn
              ? {
                  for (final level in levels)
                    if (!level.isRetail)
                      level.id: _levelPriceMinor(level, currency),
                }
              : null,
          packages: _showsPackages ? _packages : null,
        );
        if (tracking != null) {
          await container.read(stockRepositoryProvider).setTracking(
                id,
                // As its kind has it: no answer of its own is kept.
                tracked: tracking == trackingByKind ? null : tracking,
              );
        }
        if (groupChanged) {
          await container
              .read(productGroupRepositoryProvider)
              .assign([id], groupId);
        }
        return true;
      } on PackageBarcodeTakenException catch (e) {
        refused = e;
      } on PackageUnitTakenException catch (e) {
        refused = e;
      } on PackageLimitException catch (e) {
        refused = e;
      }
      return false;
    }, what: 'product');
    if (saved != true) {
      if (!mounted) return;
      final why = refused;
      final message = switch (why) {
        PackageBarcodeTakenException(:final ownerName) =>
          ownerName.isEmpty
              ? l10n.packageBarcodeSameProduct
              : l10n.packageBarcodeTaken(ownerName),
        PackageUnitTakenException(:final unitId) =>
          unitId == product.unitId
              ? l10n.packageUnitIsBase
              : l10n.packageUnitTaken,
        PackageLimitException() => l10n.packageLimitReached(
          maxPackagesPerProduct,
          '$maxPackagesPerProduct',
        ),
        _ => null,
      };
      setState(() {
        _saving = false;
        if (why is PackageUnitTakenException && why.unitId == product.unitId) {
          _unitError = message;
        }
      });
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
      return;
    }
    container.invalidate(productsListProvider);
    // A sale that is open compares its lines with the new cost.
    container.invalidate(productCostProvider);
    // The switch decides whether the product is on the stock screen at all.
    refreshVoucherData(container);
    if (featureOn(Feature.inventory)) {
      refreshStockData(container);
      if (mounted) await _countInNewUnit(container, product);
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// THE UNIT WAS CHANGED (design §9.1): "240" in pieces is not 240 cartons.
  /// A product that was counted here is counted again, at once, in the new
  /// unit — asked of whoever may count it. Left unanswered, the number stays
  /// as it is until somebody counts.
  Future<void> _countInNewUnit(
    ProviderContainer container,
    Product saved,
  ) async {
    final before = _initial;
    final id = before?.id;
    if (before == null ||
        id == null ||
        before.unitId == null ||
        saved.unitId == null ||
        before.unitId == saved.unitId ||
        !container.read(userSessionProvider).allows(Permission.adjustStock)) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    try {
      final repository = container.read(stockRepositoryProvider);
      final place = await container.read(stockPlaceProvider.future);
      final units = await container.read(unitMapProvider.future);
      if (place == null) return;
      final stock = (await repository.stockOf([id], locationId: place.id))[id];
      if (stock == null || !stock.isCounted || !mounted) return;
      String unitName(int? unitId) => units[unitId]?.nameFor(locale) ?? '';
      final counted = await showDialog<CountChoice>(
        context: context,
        builder: (_) => StockCountDialog(
          name: saved.name,
          unitName: unitName(saved.unitId),
          message: l10n.stkUnitChangedText(
            stockQty(
              stock.qtyThousandths,
              unitName(before.unitId),
              locale: locale,
            ),
            unitName(saved.unitId),
          ),
        ),
      );
      if (counted == null) return;
      await repository.count(
        productId: id,
        locationId: place.id,
        countedThousandths: counted.qtyThousandths,
      );
      refreshStockData(container);
    } on Object catch (error, stack) {
      // The product is saved; only the count is missing, and the stock list
      // has it.
      reportError(error, stack, context: 'count after a unit change');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final unitsAsync = ref.watch(unitsProvider);
    final currenciesAsync = ref.watch(currencyMapProvider);
    final baseAsync = ref.watch(baseCurrencyCodeProvider);

    // The levels a price can be given for (Retail first). Not even asked
    // for while price levels are off.
    final levelsAsync = _levelsOn
        ? ref.watch(activePriceLevelsProvider)
        : const AsyncData<List<PriceLevel>>([]);

    // The last loaded value is kept while a list is read again (a unit
    // added from the package page): the form must not start over under the
    // seller's hands.
    final currencies = currenciesAsync.value;
    final base = baseAsync.value;
    final units = unitsAsync.value;
    final levels = levelsAsync.value;
    final Widget body;
    if (_extrasError != null) {
      body = LoadErrorView(_extrasError!, _extrasStack);
    } else if (levels == null && levelsAsync.hasError) {
      body = LoadErrorView(levelsAsync.error!, levelsAsync.stackTrace);
    } else if (currencies != null &&
        base != null &&
        units != null &&
        levels != null &&
        _extrasLoaded) {
      body = _buildForm(context, l10n, locale, currencies, base, units, levels);
    } else {
      body = const Center(child: CircularProgressIndicator());
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_initial == null ? l10n.addProduct : l10n.editProduct),
      ),
      body: body,
    );
  }

  Widget _buildForm(
    BuildContext context,
    AppLocalizations l10n,
    String locale,
    Map<String, Currency> currencies,
    String baseCode,
    List<Unit> units,
    List<PriceLevel> levels,
  ) {
    final theme = Theme.of(context);
    final currency = _selectedCurrency(currencies, baseCode)!;
    final decimals = currency.decimalPlaces;
    // The tax display (Settings → Invoice → Legal & tax): off for most
    // shops, and then the rate field below is not there at all.
    final tax =
        ref.watch(invoiceSettingsProvider).value?.legal.tax ?? TaxConfig.off;
    String rateText(int bp) =>
        l10n.percentValue(formatBasisPoints(bp, locale: locale));
    final retailName = levels.isEmpty ? '' : levels.first.nameFor(locale);
    String unitName(int? id) {
      for (final unit in units) {
        if (unit.id == id) return unit.nameFor(locale);
      }
      return '';
    }

    if (_price.text.isEmpty && _initial != null) {
      // Prefill once, using the product currency's decimal places.
      _price.text = minorToInputText(
        _initial!.priceMinor,
        decimals: currency.decimalPlaces,
      );
    }
    // What is typed as the price — the Retail price — when it is one. Read
    // AFTER the prefill above: the level hints and the packages' examples
    // of a product just opened are worked out from its stored price.
    final retailMinor = parseAmountMinor(_price.text, decimals: decimals);

    // ---- Cost (profit feature) -------------------------------------------
    // In its own currency: the one chosen here, the one stored, or — for a
    // product that never had a cost — the price's. An AVERAGE (app 2.0.1:
    // worked out of what was bought) has its own.
    final productId = _initial?.id;
    final worked = _profitOn && productId != null && featureOn(Feature.purchases)
        ? ref.watch(
            productCostProvider((productId: productId, packageId: null)),
          )
        : null;
    final workedCost = worked?.value;
    final average = workedCost?.averageE6 == null ? null : workedCost;
    _hasAverage = average != null;
    final costCurrency =
        currencies[average?.currencyCode ??
            _costCurrencyCode ??
            _initial?.costCurrencyCode] ??
        currency;
    // The owner's figure: with "PIN to open settings, archive and
    // statistics" on, it is shown only once that session was unlocked.
    // (Until the setting has been read, nothing of it is shown.)
    final pinGuardsCost = _profitOn
        ? ref.watch(adminRequirePinProvider).value
        : false;
    final costLocked =
        _profitOn &&
        !_costRevealed &&
        pinGuardsCost == true &&
        !ref.watch(
          adminSessionOf(
            Permission.viewCostProfit,
            multiUser: ref.watch(multiUserProvider),
          ),
        );
    final averageShown =
        average != null && !costLocked && pinGuardsCost != null;
    final costShown =
        _profitOn &&
        average == null &&
        // (Not a field for a moment while it is being asked.)
        (worked == null || worked.hasValue || worked.hasError) &&
        !costLocked &&
        (_costRevealed || pinGuardsCost != null);
    if (costShown) {
      // Once shown it stays: what the field holds is what Save writes.
      _costRevealed = true;
      if (!_costPrefilled) {
        _costPrefilled = true;
        final stored = _initial?.costMinor;
        if (stored != null) {
          _cost.text = minorToInputText(
            stored,
            decimals: costCurrency.decimalPlaces,
          );
        }
      }
    }
    final costCurrencies = [
      for (final c in currencies.values)
        if (featureOn(Feature.multiCurrency)
            ? c.isActive || c.code == costCurrency.code
            : c.code == baseCode ||
                  c.code == currency.code ||
                  c.code == costCurrency.code)
          c,
    ];
    final typedCost = averageShown
        ? average.costMinor
        : costShown
        ? _typedCostMinor(costCurrency)
        : null;
    bool usable(Currency c) => c.code == baseCode || c.rateUpdatedAt != null;
    // What the field says under itself: that the price is below the cost,
    // or what one unit earns (same currency only — across two it would be a
    // figure in neither), or what the field is for.
    final costBelow =
        typedCost != null &&
        retailMinor != null &&
        usable(currency) &&
        usable(costCurrency) &&
        isBelowCost(
          priceMinor: retailMinor,
          priceDecimals: decimals,
          priceRate: currency.rate,
          costMinor: typedCost,
          costDecimals: costCurrency.decimalPlaces,
          costRate: costCurrency.rate,
          includedTaxRateBp: tax.enabled && tax.pricesIncludeTax
              ? tax.rateFor(_taxRateBp)
              : 0,
        );
    String costHelper() {
      if (costBelow) return l10n.costBelowPrice;
      if (typedCost == null ||
          retailMinor == null ||
          retailMinor <= 0 ||
          costCurrency.code != currency.code ||
          (tax.enabled && tax.pricesIncludeTax)) {
        return averageShown ? l10n.costAverageHelper : l10n.costHelper;
      }
      final profit = retailMinor - typedCost;
      return l10n.costProfitHint(
        formatMinor(
          profit,
          decimals: decimals,
          locale: locale,
          symbol: currency.symbol.isEmpty ? currency.code : currency.symbol,
        ),
        l10n.percentValue(
          formatBasisPoints(ratioBp(profit, retailMinor) ?? 0, locale: locale),
        ),
      );
    }
    // Without the multi-currency feature a product is priced in the base
    // currency. One that already has another currency keeps it until it
    // is moved to the base here (the only other choice then offered).
    final activeCurrencies = [
      for (final c in currencies.values)
        if (featureOn(Feature.multiCurrency)
            ? c.isActive || c.code == currency.code
            : c.code == baseCode || c.code == currency.code)
          c,
    ];

    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_initial != null && !_initial!.isActive && !_active)
            Card(
              key: const ValueKey('product-off-banner'),
              margin: const EdgeInsets.only(bottom: 16),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.fixProductOffNote),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      key: const ValueKey('product-enable'),
                      onPressed: _enable,
                      icon: const Icon(Icons.restore),
                      label: Text(l10n.fixProductEnable),
                    ),
                  ],
                ),
              ),
            ),
          TextFormField(
            controller: _name,
            decoration: InputDecoration(
              labelText: l10n.productName,
              errorText: _nameError,
            ),
            textInputAction: TextInputAction.next,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? l10n.fieldRequired : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _code,
            decoration: InputDecoration(
              labelText: l10n.productCode,
              errorText: _codeError,
            ),
            textInputAction: TextInputAction.next,
          ),
          if (featureOn(Feature.barcode)) ...[
            const SizedBox(height: 12),
            TextFormField(
              key: const ValueKey('product-barcode'),
              controller: _barcode,
              decoration: InputDecoration(
                labelText: l10n.productBarcode,
                helperText: l10n.productBarcodeHint,
                errorText: _barcodeError,
                errorMaxLines: 4,
                suffixIcon: IconButton(
                  key: const ValueKey('product-barcode-scan'),
                  tooltip: l10n.scanBarcodeTitle,
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: _scanBarcode,
                ),
              ),
              textInputAction: TextInputAction.next,
            ),
            if (_barcodeOwnerOff case final owner?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  key: const ValueKey('product-barcode-restore'),
                  onPressed: () => _restoreOwner(owner),
                  icon: const Icon(Icons.restore),
                  label: Text(
                    l10n.fixProductRestore(owner.name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Text(l10n.productKind, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<ProductKind>(
            segments: [
              ButtonSegment(
                value: ProductKind.goods,
                label: Text(l10n.kindGoods),
                icon: const Icon(Icons.shopping_basket),
              ),
              ButtonSegment(
                value: ProductKind.service,
                label: Text(l10n.kindService),
                icon: const Icon(Icons.sim_card),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          const SizedBox(height: 16),
          if (_kind == ProductKind.goods) ...[
            DropdownButtonFormField<int>(
              initialValue: _unitId,
              // The field is as wide as the form whatever its items say: a
              // long unit name ("كرتونة كبيرة للتصدير") is cut short with
              // "…" instead of pushing the arrow off the screen.
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.productUnit,
                errorText: _unitError,
                errorMaxLines: 3,
              ),
              items: [
                for (final unit in units)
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
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: SelectAllOnFocus(
                  controller: _price,
                  child: TextFormField(
                    controller: _price,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: l10n.productPrice),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    // The level hints and the packages' examples are worked
                    // out from this price as it is typed.
                    onChanged: _levelsOn || _packagesOn || _profitOn
                        ? (_) => setState(() {})
                        : null,
                    validator: (v) =>
                        parseAmountMinor(
                              v ?? '',
                              decimals: currency.decimalPlaces,
                            ) ==
                            null
                        ? l10n.invalidPrice
                        : null,
                  ),
                ),
              ),
              if (activeCurrencies.length > 1) ...[
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: currency.code,
                    decoration: InputDecoration(
                      labelText: l10n.productCurrency,
                    ),
                    items: [
                      for (final c in activeCurrencies)
                        DropdownMenuItem(value: c.code, child: Text(c.code)),
                    ],
                    onChanged: (v) => setState(() => _currencyCode = v),
                  ),
                ),
              ],
            ],
          ),
          // ---- Cost: what one unit costs the shop (profit feature) -------
          if (costLocked) ...[
            const SizedBox(height: 12),
            ListTile(
              key: const ValueKey('product-cost-hidden'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline),
              title: Text(l10n.costHidden),
              trailing: TextButton(
                key: const ValueKey('product-cost-show'),
                // The session unlocks; this form listens to it.
                onPressed: () => requireAdminAccess(
                  context,
                  permission: Permission.viewCostProfit,
                ),
                child: Text(l10n.costShow),
              ),
            ),
          ],
          // "AVERAGE COST" (app 2.0.1): read, not typed.
          if (averageShown) ...[
            const SizedBox(height: 12),
            ListTile(
              key: const ValueKey('product-average-cost'),
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${l10n.costAverage}: ${formatMinor(
                  average.costMinor!,
                  decimals: costCurrency.decimalPlaces,
                  locale: locale,
                  symbol: costCurrency.symbol.isEmpty
                      ? costCurrency.code
                      : costCurrency.symbol,
                )}',
              ),
              subtitle: Text(
                costHelper(),
                style: costBelow
                    ? TextStyle(color: theme.colorScheme.error)
                    : null,
              ),
              trailing: TextButton(
                key: const ValueKey('product-correct-cost'),
                onPressed: () => correctCost(
                  context,
                  productId: productId!,
                  name: _initial!.name,
                ),
                child: Text(l10n.costCorrect),
              ),
            ),
          ],
          if (costShown) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: SelectAllOnFocus(
                    controller: _cost,
                    child: TextFormField(
                      key: const ValueKey('product-cost'),
                      controller: _cost,
                      decoration: InputDecoration(
                        labelText: l10n.costLabel,
                        helperText: costHelper(),
                        helperMaxLines: 4,
                        helperStyle: costBelow
                            ? TextStyle(color: theme.colorScheme.error)
                            : null,
                        errorMaxLines: 3,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (v) =>
                          (v ?? '').trim().isNotEmpty &&
                              parseAmountMinor(
                                    v!,
                                    decimals: costCurrency.decimalPlaces,
                                  ) ==
                                  null
                          ? l10n.costInvalid
                          : null,
                    ),
                  ),
                ),
                if (costCurrencies.length > 1) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: KeyedSubtree(
                      key: const ValueKey('product-cost-currency'),
                      child: DropdownButtonFormField<String>(
                      // The field reads its value when it is created: a new
                      // one when the cost currency follows the price's.
                      key: ValueKey(costCurrency.code),
                      initialValue: costCurrency.code,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.costCurrencyLabel,
                      ),
                      items: [
                        for (final c in costCurrencies)
                          DropdownMenuItem(value: c.code, child: Text(c.code)),
                      ],
                      onChanged: (v) => setState(() => _costCurrencyCode = v),
                    ),
                    ),
                  ),
                ],
              ],
            ),
          ],
          // ---- Wholesale: a price for each active level above Retail ----
          if (levels.length > 1) ...[
            const SizedBox(height: 16),
            Text(l10n.priceLevelPricesTitle, style: theme.textTheme.titleSmall),
            for (final level in levels)
              if (!level.isRetail) ...[
                const SizedBox(height: 12),
                SelectAllOnFocus(
                  controller: _levelController(level, decimals),
                  child: TextFormField(
                    key: ValueKey('product-level-price-${level.id}'),
                    controller: _levelController(level, decimals),
                    textInputAction: TextInputAction.next,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.priceLevelPriceLabel(
                        level.nameFor(locale),
                      ),
                      // What the product sells at when this is left empty:
                      // the level's rule off the Retail price, or Retail.
                      helperText: retailMinor == null
                          ? null
                          : '${l10n.priceLevelEmptyFallback(formatMinor(
                                  level.ruleBasisPoints == null ? retailMinor : ruledPrice(retailMinor, level.ruleBasisPoints!, stepMinor: currency.priceRoundMinor),
                                  decimals: decimals,
                                  locale: locale,
                                ))} · '
                                '${priceLevelRuleText(l10n, level, retailName)}',
                      helperMaxLines: 3,
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isNotEmpty &&
                            parseAmountMinor(v!, decimals: decimals) == null
                        ? l10n.invalidPrice
                        : null,
                  ),
                ),
              ],
          ],
          // ---- Wholesale: the packages (GOODS only) ----------------------
          if (_showsPackages) ...[
            const SizedBox(height: 16),
            Text(l10n.packagesTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              l10n.packagesHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            for (final (index, package) in _packages.indexed)
              ListTile(
                key: ValueKey('package-row-$index'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.inventory_2_outlined),
                // "1 كرتونة = 12 قطعة، السعر 1,200" — live: it follows the
                // price and the unit typed above.
                title: Text(
                  packageExampleText(
                    l10n,
                    locale,
                    unitName: unitName(package.unitId),
                    factorThousandths: package.factorThousandths,
                    baseUnitName: unitName(_unitId),
                    price: switch (package.priceMinor ??
                        (retailMinor == null
                            ? null
                            : packagePriceFromBase(
                                retailMinor,
                                package.factorThousandths,
                                stepMinor: package.roundPrice
                                    ? currency.priceRoundMinor
                                    : 1,
                              ))) {
                      null => null,
                      final price => formatPackagePrice(
                        price,
                        currency,
                        locale,
                      ),
                    },
                  ),
                ),
                subtitle: package.barcode == null
                    ? null
                    : Text(ltrIsolate(package.barcode!)),
                onTap: () => _editPackage(
                  index,
                  currency,
                  levels,
                  costShown ? costCurrency : null,
                  averageShown ? costCurrency : null,
                ),
                trailing: PopupMenuButton<_PackageAction>(
                  key: ValueKey('package-menu-$index'),
                  onSelected: (action) => _packageAction(index, action),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: _PackageAction.up,
                      enabled: index > 0,
                      child: Text(l10n.packageMoveUp),
                    ),
                    PopupMenuItem(
                      value: _PackageAction.down,
                      enabled: index < _packages.length - 1,
                      child: Text(l10n.packageMoveDown),
                    ),
                    PopupMenuItem(
                      value: _PackageAction.remove,
                      child: Text(l10n.packageRemove),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('package-add'),
                // A package is counted in the product's unit, so that comes
                // first; and four is the most a product has.
                onPressed:
                    _unitId == null || _packages.length >= maxPackagesPerProduct
                    ? null
                    : () => _editPackage(
                        null,
                        currency,
                        levels,
                        costShown ? costCurrency : null,
                        averageShown ? costCurrency : null,
                      ),
                icon: const Icon(Icons.add),
                label: Text(l10n.packageAdd),
              ),
            ),
            if (_unitId == null || _packages.length >= maxPackagesPerProduct)
              Text(
                _unitId == null
                    ? l10n.packageNeedsUnit
                    : l10n.packageLimitReached(
                        maxPackagesPerProduct,
                        '$maxPackagesPerProduct',
                      ),
                key: const ValueKey('package-add-why-not'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
          if (tax.enabled) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              key: const ValueKey('product-tax-rate'),
              initialValue: _taxRateBp,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.productTaxRateLabel,
                helperText: tax.pricesIncludeTax
                    ? l10n.productTaxRateHintIncluded
                    : l10n.productTaxRateHintExcluded,
                helperMaxLines: 2,
              ),
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: Text(
                    l10n.productTaxRateDefault(rateText(tax.defaultRateBp)),
                  ),
                ),
                for (final bp in tax.choices(also: _taxRateBp))
                  DropdownMenuItem<int?>(value: bp, child: Text(rateText(bp))),
              ],
              onChanged: (bp) => setState(() => _taxRateBp = bp),
            ),
          ],
          const SizedBox(height: 8),
          SwitchListTile(
            title: Text(l10n.favoriteLabel),
            value: _favorite,
            onChanged: (v) => setState(() => _favorite = v),
          ),
          // Without the accounts feature there would be no way to attach an
          // account, so the switch that demands one is not offered.
          if (featureOn(Feature.accounts) && _kind == ProductKind.service)
            SwitchListTile(
              key: const ValueKey('product-requires-account'),
              title: Text(l10n.requiresAccount),
              subtitle: Text(l10n.requiresAccountHint),
              value: _requiresAccount,
              onChanged: (v) => setState(() => _requiresAccount = v),
            ),
          if (_offersCodeStock) ...[
            // SEVERAL DEVICES (app 1.4.1): a client of a shop makes and
            // edits products, but whether a product is a CARD sold from the
            // code stock — and its stock warning — is the main device's
            // (card codes live there). Greyed under the banner; the rest of
            // the form stays this device's to change.
            HubOnlyBanner(
              key: const ValueKey('product-code-stock-hub-only'),
              text: l10n.hubOnlyCardCodes,
            ),
            HubOnly(
              child: SwitchListTile(
                key: const ValueKey('product-code-stock'),
                title: Text(l10n.soldFromCodeStock),
                subtitle: Text(l10n.soldFromCodeStockHint),
                value: _codeStock,
                onChanged: (v) => setState(() => _codeStock = v),
              ),
            ),
            if (_codeStock) ...[
              HubOnly(
                child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SelectAllOnFocus(
                  controller: _threshold,
                  child: TextFormField(
                    key: const ValueKey('product-low-stock'),
                    controller: _threshold,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: l10n.lowStockThresholdLabel,
                      helperText: l10n.lowStockThresholdHint,
                    ),
                    validator: (v) =>
                        _parseThreshold(v ?? '').$1 ? null : l10n.invalidNumber,
                  ),
                ),
              ),
              ),
              // Loading codes needs a saved product to load them for.
              if (_initial != null && _initial!.soldFromCodeStock)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('product-open-stock'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ProductStockScreen(productId: _initial!.id!),
                      ),
                    ),
                    icon: const Icon(Icons.confirmation_number_outlined),
                    label: Text(l10n.manageStock),
                  ),
                ),
            ],
          ],
          // ITS GROUP (app 2.0.1): for a shop that keeps stock.
          if (featureOn(Feature.inventory))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ProductGroupField(
                groupId: _groupId,
                onChanged: (id) => setState(() => _groupId = id),
              ),
            ),
          // STOCK (app 2.0.0): nothing here while the shop keeps none.
          if (_showsTracking)
            SwitchListTile(
              key: const ValueKey('product-track-stock'),
              title: Text(l10n.stkTrack),
              value: _tracked,
              onChanged: (v) => setState(() => _tracking = v),
            ),
          if (_showsTracking &&
              _initial != null &&
              (_storedTracking ?? _initial!.kind == ProductKind.goods) &&
              ref.watch(
                userSessionProvider.select(
                  (session) => session.allows(Permission.viewStock),
                ),
              ))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('product-stock-page'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => StockProductScreen(product: _initial!),
                  ),
                ),
                icon: const Icon(Icons.warehouse_outlined),
                label: Text(l10n.stkTitle),
              ),
            ),
          if (_initial != null && !_initial!.isActive)
            SwitchListTile(
              title: Text(l10n.activeLabel),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving
                ? null
                : () => _save(currency, levels, costCurrency),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(l10n.save),
            ),
          ),
        ],
      ),
    );
  }
}
