import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/widgets/hardware_keys.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/number_pad.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/stocktake.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show formatDay;
import '../price_check/price_lookup.dart';
import '../../data/repositories/sale_costing.dart';
import '../products/correct_cost.dart';
import '../products/cost_providers.dart';
import '../products/product_form_screen.dart';
import '../products/product_groups.dart';
import '../products/products_providers.dart';
import '../sale/new_barcode_item_dialog.dart';
import '../sale/sale_providers.dart';
import '../security/admin_lock.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/code_scan_screen.dart';
import 'location_providers.dart';
import 'stock_dialogs.dart';
import 'stock_providers.dart';
import 'stock_text.dart';
import 'stock_widgets.dart';
import 'stocktake_screens.dart';

/// COUNTING THE STOCK (app 2.0.0, docs/inventory-design.md §4.3), made for
/// speed: scan → the number pad is open → type → scan the next one. Nothing
/// else to tap.
///
/// - The product on the page is saved by the next scan, by "Save", and when
///   the page is left. EACH LINE TAKES EFFECT AT ONCE: the shop goes on
///   selling, several phones count at the same time, and the work can stop
///   for a week.
/// - "+1 per scan": every scan of the same product is one more; another
///   product's scan saves it.
/// - A carton's barcode is counted in cartons, and added up in pieces.
/// - A product counted before asks "Add or replace?" first.
/// - An unknown barcode: the dialog the sale has — a new product, or the
///   barcode of one the shop has.
/// - Without a barcode: the search, or the list of what is not counted yet.
///
/// The camera, a hardware scanner (a keyboard that types digits and Enter)
/// and typing all end in [_StockCountScreenState._look].
///
/// IN A STOCKTAKE ([stocktake], app 2.0.2, §6.4) the same page writes the
/// stocktake's lines instead: nothing takes effect until the main device
/// applies it, lines of one product are ADDED (the same thing stands on two
/// shelves), the number there should be is shown only when the stocktake
/// says so, and a mistake is counted again in place of its line.
class StockCountScreen extends ConsumerStatefulWidget {
  const StockCountScreen({super.key, this.groupId, this.stocktake});

  /// Counting one group of products first (app 2.0.1): what is left to
  /// count is that group's. Scanning counts anything, as ever.
  final int? groupId;

  /// Counting for this stocktake (app 2.0.2).
  final Stocktake? stocktake;

  @override
  ConsumerState<StockCountScreen> createState() => _StockCountScreenState();
}

/// The product that is being counted.
class _Entry {
  _Entry({
    required this.product,
    required this.add,
    required this.before,
    this.packageName,
    this.factorThousandths = 1000,
    this.expected,
  });

  final Product product;

  /// In a stocktake that shows it: what there should be.
  final int? expected;

  /// On top of [before] (a second shelf) instead of in its place.
  final bool add;

  /// What the app says now; null = never counted.
  final int? before;

  /// Counted in this package ("Carton"), of [factorThousandths] base units.
  final String? packageName;
  final int factorThousandths;

  /// The number pad's buffer (plain text), while a number is typed.
  String text = '';

  /// What was scanned so far in "+1 per scan", in base units.
  int tally = 0;

  /// The date on the packages (app 2.0.6); nobody has to.
  DateTime? expiresAt;

  /// What was counted, in base units; null = nothing yet.
  int? get qty {
    if (tally > 0) return tally;
    if (text.isEmpty) return null;
    final typed = parsePlainQuantityThousandths(text);
    return typed == null ? null : typed * factorThousandths ~/ 1000;
  }
}

class _StockCountScreenState extends ConsumerState<StockCountScreen>
    with WidgetsBindingObserver {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  late int? _group = widget.groupId;

  /// In a stocktake: where the lines are being counted ("fridge").
  final _where = TextEditingController();
  bool _onePerScan = false;
  _Entry? _entry;
  List<Product> _matches = const [];

  /// What was counted in this visit, the latest first.
  final List<({Product product, int qty})> _done = [];

  /// Every lookup takes a number; an answer that is not the latest is
  /// dropped.
  int _request = 0;

  /// Scans wait for each other: a hardware scanner is faster than a dialog.
  Future<void> _work = Future.value();

  /// The shop's data outlives this page: what is on it is counted even when
  /// it is being closed.
  late final ProviderContainer _container;

  // A USB / Bluetooth scanner types the code and Enter: the same rule as on
  // the price check — into the search box while no field has the focus.
  late final HardwareSearch _keys;

  static const int _maxDigits = 9;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _keys = HardwareSearch(
      page: this,
      controller: _search,
      // (While a product is being counted the keys are its number.)
      enabled: () => _entry == null || _matches.isNotEmpty,
      onSubmit: _submit,
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _keys.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    _searchFocus.dispose();
    _where.dispose();
    super.dispose();
  }

  /// The app goes to the background — perhaps for good: what was typed is
  /// counted.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_commit());
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ---- Finding -------------------------------------------------------------

  /// Typing a name lists what contains it.
  Future<void> _typed(String raw) async {
    final request = ++_request;
    if (cleanSaleQuery(raw).isEmpty) {
      setState(() => _matches = const []);
      return;
    }
    final results =
        await searchForSale(ref.read(productRepositoryProvider), raw);
    if (!mounted || request != _request) return;
    setState(() => _matches = results.products);
  }

  /// Enter, a scanner's Enter, or the camera.
  void _submit(String raw) {
    _request++;
    _search.clear();
    setState(() => _matches = const []);
    if (raw.trim().isEmpty) return;
    _queue(() => _look(raw));
  }

  /// One after the other: a scan that comes while a dialog is open waits
  /// for it.
  void _queue(Future<void> Function() next) {
    _work = _work.then((_) => next()).catchError(
      (Object error, StackTrace stack) {
        reportError(error, stack, context: 'stock count');
      },
    );
  }

  Future<void> _scan() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    _submit(scanned);
  }

  Future<void> _look(String raw) async {
    if (!mounted) return;
    final found = await lookUpPrice(
      products: _container.read(productRepositoryProvider),
      pricing: _container.read(pricingRepositoryProvider),
      raw: raw,
    );
    if (!mounted) return;
    switch (found) {
      case PriceLookupFound(:final product, :final packageId):
        await _choose(product, packageId: packageId, scanned: true);
      case PriceLookupMatches(:final products):
        setState(() => _matches = products);
      case PriceLookupNotFound(:final query):
        // A barcode nobody has: the dialog of the sale. A name nobody has
        // is only said — nothing is made from a typing mistake.
        final barcode = normalizeBarcode(query);
        if (RegExp(r'^\d{6,}$').hasMatch(barcode)) {
          await _unknown(barcode);
        } else {
          _say(AppLocalizations.of(context).stkNotFound);
        }
    }
  }

  /// The barcode belongs to nothing: a new product, or a product the shop
  /// has. Either way it is counted at once.
  Future<void> _unknown(String barcode) async {
    final choice = await showDialog<BarcodeItemChoice>(
      context: context,
      builder: (_) => NewBarcodeItemDialog(barcode: barcode),
    );
    if (choice == null || !mounted) return;
    final products = _container.read(productRepositoryProvider);
    Product? product;
    switch (choice) {
      case LinkProductChoice(product: final picked):
        product = await _link(picked, barcode);
      case NewProductChoice(:final name):
        final existing = await products.findByName(name);
        if (!mounted) return;
        if (existing != null) {
          product = await _link(existing, barcode);
        } else {
          // Its price, its unit: the form every product is made with.
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ProductFormScreen(newName: name, newBarcode: barcode),
            ),
          );
          product = await products.findByBarcode(barcode);
        }
    }
    if (product == null || !mounted) return;
    await _choose(product, scanned: true);
  }

  Future<Product?> _link(Product product, String barcode) async {
    final products = _container.read(productRepositoryProvider);
    // A barcode onto a product is the product edited.
    if (!await authorize(context, Permission.manageProducts)) return null;
    if (!mounted) return null;
    final result = await products.assignBarcode(product.id!, barcode);
    if (!mounted) return null;
    if (result == BarcodeAssignResult.hasOther) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (_) => ReplaceBarcodeDialog(
          productName: product.name,
          oldBarcode: product.barcode ?? '',
          newBarcode: barcode,
        ),
      );
      if (!mounted) return null;
      // Counted all the same, under the barcode it has.
      if (replace != true) return product;
      await products.assignBarcode(product.id!, barcode, replace: true);
    }
    if (!product.isActive) await products.setActive(product.id!, true);
    _container
      ..invalidate(productsListProvider)
      ..invalidate(favoriteProductsProvider);
    return products.getById(product.id!);
  }

  /// [product] is the one to count now; what was on the page is saved first.
  Future<void> _choose(
    Product product, {
    int? packageId,
    bool scanned = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    final id = product.id!;
    var factor = 1000;
    String? packageName;
    if (packageId != null) {
      final packages =
          await _container.read(pricingRepositoryProvider).packagesOf(id);
      final units = await _container.read(unitMapProvider.future);
      for (final package in packages) {
        if (package.id != packageId) continue;
        factor = package.factorThousandths;
        packageName = units[package.unitId]?.nameFor(locale) ?? '';
      }
      if (!mounted) return;
    }
    final now = _entry;
    if (_onePerScan && scanned && now != null && now.product.id == id) {
      setState(() => now.tally += factor);
      return;
    }
    if (!await _commit() || !mounted) return;
    final take = widget.stocktake;
    final placeId =
        take?.locationId ?? (await _container.read(stockViewPlaceProvider.future))?.id;
    if (placeId == null || !mounted) return;
    final stock = (await _container
        .read(stockRepositoryProvider)
        .stockOf([id], locationId: placeId))[id];
    if (!mounted) return;
    if (stock == null) {
      _say(l10n.stkNotTracked(product.name));
      return;
    }
    if (take != null) {
      // Lines are added: what this stocktake has of it so far.
      final so = await _container
          .read(stocktakeRepositoryProvider)
          .countedSoFar(take.id, id);
      if (!mounted) return;
      _searchFocus.unfocus();
      _search.clear();
      setState(() {
        _matches = const [];
        _entry = _Entry(
          product: product,
          add: true,
          before: so > 0 ? so : null,
          packageName: packageName,
          factorThousandths: factor,
          expected: take.hideExpected || !stock.isCounted
              ? null
              : stock.qtyThousandths,
        );
        if (_onePerScan && scanned) _entry!.tally = factor;
      });
      return;
    }
    var add = false;
    if (stock.isCounted) {
      final units = await _container.read(unitMapProvider.future);
      if (!mounted) return;
      final unit = units[product.unitId]?.nameFor(locale);
      final answer = await showDialog<bool>(
        context: context,
        builder: (_) => AlreadyCountedDialog(
          name: product.name,
          qty: stockQty(stock.qtyThousandths, unit, locale: locale),
        ),
      );
      if (answer == null || !mounted) return;
      add = answer;
    }
    _searchFocus.unfocus();
    _search.clear();
    setState(() {
      _matches = const [];
      _entry = _Entry(
        product: product,
        add: add,
        before: stock.isCounted ? stock.qtyThousandths : null,
        packageName: packageName,
        factorThousandths: factor,
      );
      if (_onePerScan && scanned) _entry!.tally = factor;
    });
  }

  // ---- Saving --------------------------------------------------------------

  /// Counts what is on the page. False when it could not be written (said);
  /// true also when there was nothing to count.
  Future<bool> _commit() async {
    final entry = _entry;
    if (entry == null) return true;
    final qty = entry.qty;
    // Off the page before it is written: a second tap writes nothing twice.
    _entry = null;
    if (mounted) setState(() {});
    if (qty == null) return true;
    final take = widget.stocktake;
    if (take != null) return _commitLine(take, entry, qty);
    try {
      final place = await _container.read(stockViewPlaceProvider.future);
      if (place == null) return false;
      final total = await _container.read(stockRepositoryProvider).count(
            productId: entry.product.id!,
            locationId: place.id,
            countedThousandths: qty,
            add: entry.add,
            expiresAt: entry.expiresAt,
          );
      _done
        ..removeWhere((line) => line.product.id == entry.product.id)
        ..insert(0, (product: entry.product, qty: total));
      refreshStockData(_container);
      if (mounted) setState(() {});
      return true;
    } on Object catch (error, stack) {
      final refused = isDeviceRefusal(error);
      if (!refused) reportError(error, stack, context: 'stock count');
      // Nothing was written: it is on the page again.
      _entry = entry;
      if (mounted) {
        setState(() {});
        final l10n = AppLocalizations.of(context);
        _say(refused ? deviceRefusalText(l10n, error) : l10n.saveFailedGeneric);
      }
      return false;
    }
  }

  /// One line of the stocktake [take]: added to the others of the product.
  Future<bool> _commitLine(Stocktake take, _Entry entry, int qty) async {
    try {
      await _container.read(stocktakeRepositoryProvider).count(
            take.id,
            productId: entry.product.id!,
            countedThousandths: qty,
            place: _where.text,
            expiresAt: qty > 0 ? entry.expiresAt : null,
          );
      _done
        ..removeWhere((line) => line.product.id == entry.product.id)
        ..insert(0, (product: entry.product, qty: (entry.before ?? 0) + qty));
      refreshPlaceData(_container);
      if (mounted) setState(() {});
      return true;
    } on Object catch (error, stack) {
      final closed = error is StocktakeException;
      final refused = isDeviceRefusal(error);
      if (!refused && !closed) {
        reportError(error, stack, context: 'stocktake count');
      }
      // Nothing was written: it is on the page again — unless the
      // stocktake is over, and nothing more can be.
      if (!closed) _entry = entry;
      if (mounted) {
        setState(() {});
        final l10n = AppLocalizations.of(context);
        _say(
          closed
              ? l10n.sttClosed
              : refused
                  ? deviceRefusalText(l10n, error)
                  : l10n.saveFailedGeneric,
        );
      }
      return false;
    }
  }

  /// A line of this device counted wrong: the right number takes its
  /// place (0 = it was not there at all).
  Future<void> _replace(StocktakeLine line) async {
    final take = widget.stocktake;
    if (take == null) return;
    final locale = ref.read(appLocaleProvider).languageCode;
    final qty = await showDialog<int>(
      context: context,
      builder: (_) => StocktakeReplaceDialog(
        name: line.productName,
        was: stockQty(line.countedThousandths, line.baseUnitName, locale: locale),
      ),
    );
    if (qty == null || !mounted) return;
    try {
      await _container.read(stocktakeRepositoryProvider).count(
            take.id,
            productId: line.productId!,
            countedThousandths: qty,
            place: line.place,
            replacesId: line.id,
            expiresAt: qty > 0 ? line.expiresAt : null,
          );
      refreshPlaceData(_container);
    } on StocktakeException {
      if (mounted) _say(AppLocalizations.of(context).sttClosed);
    } on Object catch (error, stack) {
      if (isDeviceRefusal(error)) {
        if (mounted) {
          _say(deviceRefusalText(AppLocalizations.of(context), error));
        }
        return;
      }
      reportError(error, stack, context: 'stocktake replace');
    }
  }

  Future<void> _saveAndScan() async {
    if (!await _commit() || !mounted) return;
    await _scan();
  }

  /// "Cost", for whoever may see costs: filled in from the product.
  Future<void> _cost(Product product) async {
    // One that has an average (app 2.0.1) is corrected, with a reason.
    final known = await SaleCosting.costOf(
      _container.read(databaseProvider).db,
      product.id!,
    );
    if (!mounted) return;
    if (known.averageE6 != null) {
      await correctCost(context, productId: product.id!, name: product.name);
      return;
    }
    if (!await requireAdminAccess(
          context,
          permission: Permission.viewCostProfit,
        ) ||
        !mounted) {
      return;
    }
    if (!await authorize(context, Permission.manageProducts) || !mounted) {
      return;
    }
    final products = _container.read(productRepositoryProvider);
    final ctx = await _container.read(currencyContextProvider.future);
    final fresh = await products.getById(product.id!);
    if (fresh == null || !mounted) return;
    final currency =
        ctx.lookup(fresh.costCurrencyCode ?? fresh.currencyCode) ?? ctx.base;
    final cost = await showDialog<int>(
      context: context,
      builder: (_) => StockCostDialog(
        name: fresh.name,
        currencyCode: currency.code,
        decimals: currency.decimalPlaces,
        costMinor: fresh.costMinor,
      ),
    );
    if (cost == null || !mounted) return;
    await products.setCost(
      fresh.id!,
      costMinor: cost,
      currencyCode: currency.code,
    );
    refreshCosts(_container);
  }

  /// The date on the packages that are being counted.
  Future<void> _expiry(_Entry entry) async {
    final now = ShopClock.now().toLocal();
    final picked = await showDatePicker(
      context: context,
      initialDate: entry.expiresAt ?? now,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null || !mounted) return;
    setState(() => entry.expiresAt = picked);
  }

  // ---- The number pad ------------------------------------------------------

  void _type(_Entry entry, String text) => setState(() {
        entry
          ..text = text
          ..tally = 0;
      });

  void _separator(_Entry entry) {
    if (entry.text.contains('.')) return;
    _type(entry, entry.text.isEmpty ? '0.' : '${entry.text}.');
  }

  void _back(_Entry entry) => _type(
        entry,
        entry.text.isEmpty
            ? ''
            : entry.text.substring(0, entry.text.length - 1),
      );

  /// What is typed of [entry], to be put back after a scan.
  VoidCallback _remember(_Entry entry) {
    final (text, tally) = (entry.text, entry.tally);
    return () => setState(() {
          entry
            ..text = text
            ..tally = tally;
        });
  }

  void _digit(_Entry entry, String digit) {
    var text = entry.text;
    if (text.contains('.')) {
      if (text.length - text.indexOf('.') - 1 >= 3) return;
    } else if (text == '0') {
      text = '';
    }
    if (text.replaceAll('.', '').length >= _maxDigits) return;
    _type(entry, '$text$digit');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final entry = _entry;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final sideways = isSidewaysPhone(context);

    final searchRow = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('count-search'),
              controller: _search,
              focusNode: _searchFocus,
              onChanged: _typed,
              onSubmitted: _submit,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.searchProductsHint,
                prefixIcon: const Icon(Icons.search),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                isDense: true,
              ),
            ),
          ),
          if (featureOn(Feature.barcode)) ...[
            const SizedBox(width: 8),
            IconButton.filled(
              key: const ValueKey('count-scan'),
              tooltip: l10n.scanBarcodeTitle,
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _saveAndScan,
            ),
          ],
        ],
      ),
    );

    final Widget page;
    if (_matches.isNotEmpty) {
      page = ListView.builder(
        key: const ValueKey('count-matches'),
        itemCount: _matches.length,
        itemBuilder: (context, index) => ListTile(
          key: ValueKey('count-match-${_matches[index].id}'),
          title: Text(_matches[index].name),
          onTap: () => _choose(_matches[index]),
        ),
      );
    } else if (entry != null) {
      page = _entryPage(entry, locale, sideways: sideways, pad: !keyboardUp);
    } else {
      page = _idlePage(locale);
    }

    return PopScope(
      // Leaving the page counts what is on it.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!await _commit()) return;
        if (navigator.mounted) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.stocktake == null
                ? l10n.stkCountTitlePage
                : stocktakeTitle(l10n, widget.stocktake!),
          ),
        ),
        body: HardwareKeypad(
          // The number of the product on the page (app 2.0.5). A scanner is
          // told from a person: its code is the next product.
          enabled: entry != null && _matches.isEmpty,
          onDigit: (digit) => _digit(entry!, digit),
          onSeparator: () => _separator(entry!),
          onBackspace: () => _back(entry!),
          onClear: () => _type(entry!, ''),
          onEnter: entry?.qty == null ? null : _commit,
          remember: () => _remember(entry!),
          onScan: _submit,
          child: Column(
            children: [
              searchRow,
              Expanded(child: page),
            ],
          ),
        ),
      ),
    );
  }

  /// Nothing on the page: how a scan counts, what was counted just now, and
  /// what is not counted yet.
  Widget _idlePage(String locale) {
    if (widget.stocktake case final take?) return _stocktakeIdle(take, locale);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final group = _group;
    final progress = ref
        .watch(
          group == null
              ? stockProgressProvider
              : stockGroupProgressProvider(group),
        )
        .value;
    final open = ref
        .watch(
          stockListProvider(
            (
              filter: StockFilter.notCounted,
              query: '',
              groupId: group,
              limit: 100,
            ),
          ),
        )
        .value;
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );
    return ListView(
      key: const ValueKey('count-idle'),
      padding:
          EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SegmentedButton<bool>(
            key: const ValueKey('count-mode'),
            segments: [
              ButtonSegment(value: false, label: Text(l10n.stkModeType)),
              ButtonSegment(value: true, label: Text(l10n.stkModeOne)),
            ],
            selected: {_onePerScan},
            onSelectionChanged: (mode) =>
                setState(() => _onePerScan = mode.first),
          ),
        ),
        ProductGroupBar(
          selected: group,
          onSelected: (groupId) => setState(() => _group = groupId),
        ),
        if (progress != null) StockProgressLine(progress: progress),
        if (_done.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(l10n.stkCountHint, textAlign: TextAlign.center),
          )
        else ...[
          header(l10n.stkCountedJustNow),
          for (final line in _done.take(20))
            ListTile(
              key: ValueKey('count-done-${line.product.id}'),
              dense: true,
              leading: const Icon(Icons.check),
              title: Text(line.product.name),
              trailing: StockQtyText(
                stockQty(
                  line.qty,
                  unitNameOf(ref, line.product.unitId),
                  locale: locale,
                ),
              ),
              onTap: () => _choose(line.product),
            ),
        ],
        if (open != null) ...[
          header(open.isEmpty ? l10n.stkAllCounted : l10n.stkNextUncounted),
          for (final item in open)
            ListTile(
              key: ValueKey('count-open-${item.product.id}'),
              dense: true,
              title: Text(item.product.name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _choose(item.product),
            ),
        ],
      ],
    );
  }

  /// In a stocktake: where it is being counted, and this device's lines —
  /// each can be counted again.
  Widget _stocktakeIdle(Stocktake take, String locale) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final mine = ref.watch(stocktakeMyLinesProvider(take.id)).value ?? const [];
    return ListView(
      key: const ValueKey('count-idle'),
      padding:
          EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SegmentedButton<bool>(
            key: const ValueKey('count-mode'),
            segments: [
              ButtonSegment(value: false, label: Text(l10n.stkModeType)),
              ButtonSegment(value: true, label: Text(l10n.stkModeOne)),
            ],
            selected: {_onePerScan},
            onSelectionChanged: (mode) =>
                setState(() => _onePerScan = mode.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            key: const ValueKey('stocktake-where'),
            controller: _where,
            maxLength: 40,
            decoration: InputDecoration(
              labelText: l10n.sttWhere,
              hintText: l10n.sttWhereHint,
              isDense: true,
              counterText: '',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            take.hideExpected ? l10n.sttCountHintHidden : l10n.sttCountHint,
            textAlign: TextAlign.center,
          ),
        ),
        if (mine.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              l10n.sttMyLines,
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: theme.colorScheme.primary),
            ),
          ),
        for (final line in mine)
          ListTile(
            key: ValueKey('stocktake-line-${line.id}'),
            dense: true,
            enabled: !line.replaced && line.productId != null,
            title: Text(
              line.productName,
              style: line.replaced
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: (line.place ?? '').isEmpty ? null : Text(line.place!),
            trailing: StockQtyText(
              stockQty(line.countedThousandths, line.baseUnitName,
                  locale: locale),
            ),
            onTap: line.replaced || line.productId == null
                ? null
                : () => _replace(line),
          ),
      ],
    );
  }

  Widget _entryPage(
    _Entry entry,
    String locale, {
    required bool sideways,
    required bool pad,
  }) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final unit = unitNameOf(ref, entry.product.unitId);
    final qty = entry.qty;
    final package = entry.packageName;
    // What is typed is in cartons when a carton was scanned.
    final shown = entry.tally > 0
        ? stockQty(entry.tally, unit, locale: locale)
        : entry.text.isEmpty
            ? '–'
            : '${localizeDigits(entry.text, locale)} ${package ?? unit}'.trim();
    final costs = featureOn(Feature.profit) &&
        ref.watch(
          userSessionProvider
              .select((session) => session.allows(Permission.viewCostProfit)),
        );
    final facts = [
      if (package != null)
        l10n.stkPerPackage(
          package,
          stockQty(entry.factorThousandths, unit, locale: locale),
        ),
      if (package != null && entry.tally == 0 && qty != null)
        l10n.stkIsInAll(stockQty(qty, unit, locale: locale)),
      if (entry.add && entry.before != null)
        l10n.stkAddsTo(stockQty(entry.before!, unit, locale: locale)),
      if (entry.expected case final expected?)
        l10n.sttExpected(stockQty(expected, unit, locale: locale)),
    ];

    final what = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          entry.product.name,
          key: const ValueKey('count-product'),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge,
        ),
        SizedBox(
          height: 56,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              shown,
              key: const ValueKey('count-value'),
              style: theme.textTheme.displaySmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
        ),
        for (final fact in facts)
          Text(
            fact,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton(
              key: const ValueKey('count-drop'),
              onPressed: () => setState(() => _entry = null),
              child: Text(l10n.stkNotThisOne),
            ),
            TextButton.icon(
              key: const ValueKey('count-expires'),
              onPressed: () => _expiry(entry),
              icon: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                entry.expiresAt == null
                    ? l10n.purExpires
                    : l10n.purExpiresOn(formatDay(entry.expiresAt!, locale)),
              ),
            ),
            if (costs)
              TextButton.icon(
                key: const ValueKey('count-cost'),
                onPressed: () => _cost(entry.product),
                icon: const Icon(Icons.sell_outlined, size: 18),
                label: Text(l10n.costLabel),
              ),
          ],
        ),
      ],
    );

    Widget keypad(double height) {
      final (keyHeight, gap) = NumberPad.sizeFor(
        height.clamp(NumberPad.minHeight, NumberPad.height).toDouble(),
      );
      return NumberPad(
        locale: locale,
        separatorEnabled: true,
        keyHeight: keyHeight,
        keyGap: gap,
        onDigit: (digit) => _digit(entry, digit),
        onSeparator: () => _separator(entry),
        onBackspace: () => _back(entry),
        onClear: () => _type(entry, ''),
      );
    }

    final buttons = Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: const ValueKey('count-save'),
            onPressed: qty == null ? null : _commit,
            child: Text(l10n.save),
          ),
        ),
        if (featureOn(Feature.barcode)) ...[
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              key: const ValueKey('count-save-scan'),
              onPressed: _saveAndScan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(l10n.stkSaveScan, textAlign: TextAlign.center),
            ),
          ),
        ],
      ],
    );

    // A PHONE HELD SIDEWAYS: the pad beside the product, as on the return
    // page.
    if (sideways) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child:
                  Column(children: [what, const SizedBox(height: 8), buttons]),
            ),
          ),
          if (pad)
            SizedBox(
              width: 264,
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: keypad(box.maxHeight),
                ),
              ),
            ),
        ],
      );
    }
    return Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: what,
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pad) keypad(MediaQuery.sizeOf(context).height * 0.36),
                const SizedBox(height: 4),
                buttons,
              ],
            ),
          ),
        ),
      ],
    );
  }
}
