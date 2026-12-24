import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/l10n/languages.dart';
import '../../core/licensing/license_status.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/money/quantity.dart';
import '../../core/providers.dart';
import '../../core/widgets/hardware_keys.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/purchase_order.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import '../price_check/price_lookup.dart';
import '../products/products_providers.dart';
import '../sale/sale_providers.dart';
import '../security/audit_providers.dart';
import '../stock/stock_dialogs.dart' show StockQtyField;
import '../stock/stock_text.dart' show stockQty;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../vouchers/code_scan_screen.dart';
import 'order_providers.dart';
import 'purchase_paper_screens.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'suppliers_screen.dart';

/// One product on the list being put together, with why it is there.
class _Row {
  const _Row(this.line, this.why, {this.packagePrice});

  final OrderLine line;

  /// Null = its stock is not kept: nothing to say about it.
  final OrderSuggestion? why;

  /// The price the line had when it was suggested, for the package it was
  /// suggested in (another package has another price: none is guessed).
  final ({int? packageId, int minor})? packagePrice;

  _Row withLine(OrderLine line) =>
      _Row(line, why, packagePrice: packagePrice);
}

/// ONE ORDER BEING PUT TOGETHER (app 2.0.6, docs/inventory-design.md
/// §11.2): what the page "What to order" suggests for a supplier — or an
/// empty list —, corrected by hand, then sent, printed or only kept.
///
/// "Send or print" keeps the order first and then opens its paper, with
/// WhatsApp, printing and A4 as every paper has them. An order moves no
/// stock and owes nothing; from then on it counts as "already ordered".
class OrderEditScreen extends ConsumerStatefulWidget {
  const OrderEditScreen({
    super.key,
    this.supplierId,
    this.suggest = true,
  });

  /// Null = not chosen yet: the products without a supplier, or an order
  /// that begins empty.
  final int? supplierId;

  /// Begins with what is to be ordered; else empty.
  final bool suggest;

  @override
  ConsumerState<OrderEditScreen> createState() => _OrderEditScreenState();
}

class _OrderEditScreenState extends ConsumerState<OrderEditScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _note = TextEditingController();

  List<_Row>? _rows;
  Supplier? _supplier;
  Map<int, int> _daysOut = const {};
  Map<int, Unit> _units = const {};
  bool _prices = false;
  bool _changed = false;
  bool _saving = false;
  bool _done = false;
  (Object, StackTrace)? _failed;
  List<Product> _matches = const [];
  int _request = 0;

  /// Scans wait for each other.
  Future<void> _work = Future.value();

  late final ProviderContainer _container;
  late final HardwareSearch _keys;

  String get _language => _container.read(appLocaleProvider).languageCode;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _keys = HardwareSearch(
      page: this,
      controller: _search,
      onSubmit: _submit,
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _keys.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _note.dispose();
    super.dispose();
  }

  // ---- The list -------------------------------------------------------------------

  Future<List<OrderSuggestion>> _suggestions({Set<int>? only}) async =>
      _container.read(orderRepositoryProvider).suggestions(
            coverDays: await _container.read(orderCoverDaysProvider.future),
            only: only,
            packages: featureOn(Feature.packages),
          );

  Future<void> _load() async {
    try {
      final id = widget.supplierId;
      final supplier = id == null
          ? null
          : await _container.read(supplierRepositoryProvider).byId(id);
      // (The decimals of every amount on the page.)
      await _container.read(currenciesProvider.future);
      final units = await _container.read(unitMapProvider.future);
      final rows = [
        if (widget.suggest)
          for (final line in await _suggestions())
            if (line.counted &&
                line.orderThousandths > 0 &&
                line.supplierId == id)
              _rowOf(line, line.orderThousandths),
      ];
      final out = await _container
          .read(orderRepositoryProvider)
          .daysOut([for (final row in rows) row.line.productId]);
      if (!mounted) return;
      setState(() {
        _supplier = supplier;
        _units = units;
        _rows = rows;
        _daysOut = out;
      });
    } on Object catch (error, stack) {
      reportError(error, stack, context: 'order list');
      if (mounted) setState(() => _failed = (error, stack));
    }
  }

  String? _unitName(String? ar, String? en) => ar == null && en == null
      ? null
      : localizedName(
          ar: ar ?? en!,
          en: en ?? ar!,
          languageCode: _language,
        );

  _Row _rowOf(OrderSuggestion line, int qty) {
    final base = _unitName(line.unitAr, line.unitEn);
    final package = line.package;
    return _Row(
      OrderLine(
        productId: line.productId,
        name: line.name,
        code: line.code,
        packageId: package?.id,
        packageFactorThousandths: package?.factorThousandths,
        unitName: package == null
            ? base
            : _unitName(package.unitAr, package.unitEn),
        baseUnitName: base,
        qtyThousandths: qty,
        priceMinor: line.lastPriceMinor,
      ),
      line,
      packagePrice: line.lastPriceMinor == null
          ? null
          : (packageId: package?.id, minor: line.lastPriceMinor!),
    );
  }

  /// THE CURRENCY OF THE ORDER'S PRICES: the one most of its products were
  /// last bought in. A price in another currency is left out, never
  /// converted.
  String? get _currency {
    final counts = <String, int>{};
    for (final row in _rows ?? const <_Row>[]) {
      if (row.line.priceMinor == null) continue;
      final code = row.why?.lastPriceCurrency;
      if (code != null) counts[code] = (counts[code] ?? 0) + 1;
    }
    final usual = _supplier?.currencyCode;
    String? best;
    for (final MapEntry(key: code, value: n) in counts.entries) {
      if (best == null ||
          n > counts[best]! ||
          n == counts[best]! && code == usual) {
        best = code;
      }
    }
    return best;
  }

  int? _priceOf(_Row row, String? currency) =>
      currency != null && row.why?.lastPriceCurrency == currency
          ? row.line.priceMinor
          : null;

  // ---- Finding a product -------------------------------------------------------------

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _typed(String raw) async {
    final request = ++_request;
    if (cleanSaleQuery(raw).isEmpty) {
      setState(() => _matches = const []);
      return;
    }
    final results =
        await searchForSale(_container.read(productRepositoryProvider), raw);
    if (!mounted || request != _request) return;
    setState(() => _matches = results.products);
  }

  void _submit(String raw) {
    _request++;
    _search.clear();
    setState(() => _matches = const []);
    if (raw.trim().isEmpty || _rows == null) return;
    _queue(() => _look(raw));
  }

  void _queue(Future<void> Function() next) {
    _work = _work.then((_) => next()).catchError(
      (Object error, StackTrace stack) {
        reportError(error, stack, context: 'order line');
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
        await _add(product, packageId: packageId);
      case PriceLookupMatches(:final products):
        setState(() => _matches = products);
        _search.text = raw.trim();
      case PriceLookupNotFound():
        _say(AppLocalizations.of(context).stkNotFound);
    }
  }

  /// [product] joins the order: "how many?" opens. One that is on it
  /// already opens the line it has.
  Future<void> _add(Product product, {int? packageId}) async {
    final rows = _rows;
    if (rows == null) return;
    _searchFocus.unfocus();
    _search.clear();
    setState(() => _matches = const []);
    final at = rows.indexWhere((row) => row.line.productId == product.id);
    if (at >= 0) return _edit(at);
    final why = (await _suggestions(only: {product.id!})).firstOrNull;
    if (!mounted) return;
    var row = why == null
        ? _Row(
            OrderLine(
              productId: product.id!,
              name: product.name,
              code: product.code,
              unitName: _units[product.unitId]?.nameFor(_language),
              baseUnitName: _units[product.unitId]?.nameFor(_language),
              qtyThousandths: 0,
            ),
            null,
          )
        : _rowOf(why, why.orderThousandths);
    final packages = await _packagesOf(product.id!);
    if (!mounted) return;
    // (The package whose barcode was scanned.)
    if (packageId != null && packageId != row.line.packageId) {
      final scanned =
          packages.where((package) => package.id == packageId).firstOrNull;
      if (scanned != null) row = _inPackage(row, scanned, 0);
    }
    final choice = await _ask(row, packages, isNew: true);
    if (choice == null || !mounted) return;
    if (choice.qtyThousandths <= 0) return;
    final out = await _container
        .read(orderRepositoryProvider)
        .daysOut([product.id!]);
    if (!mounted) return;
    setState(() {
      _rows = [
        ..._rows!,
        _inPackage(row, choice.package, choice.qtyThousandths),
      ];
      _daysOut = {..._daysOut, ...out};
      _changed = true;
    });
  }

  Future<List<ProductPackage>> _packagesOf(int productId) async =>
      featureOn(Feature.packages)
          ? await _container
              .read(pricingRepositoryProvider)
              .packagesOf(productId)
          : const [];

  /// [row] ordered in [package] (null = its own unit). The last price goes
  /// with the package it was for.
  _Row _inPackage(_Row row, ProductPackage? package, int qty) {
    final line = row.line;
    final price = row.packagePrice;
    return row.withLine(
      OrderLine(
        productId: line.productId,
        name: line.name,
        code: line.code,
        packageId: package?.id,
        packageFactorThousandths: package?.factorThousandths,
        unitName: package == null
            ? line.baseUnitName
            : _units[package.unitId]?.nameFor(_language),
        baseUnitName: line.baseUnitName,
        qtyThousandths: qty,
        priceMinor:
            price != null && price.packageId == package?.id ? price.minor : null,
      ),
    );
  }

  Future<OrderQtyChoice?> _ask(
    _Row row,
    List<ProductPackage> packages, {
    required bool isNew,
  }) =>
      showDialog<OrderQtyChoice>(
        context: context,
        builder: (_) => OrderQtyDialog(
          line: row.line,
          packages: packages,
          units: _units,
          isNew: isNew,
        ),
      );

  Future<void> _edit(int index) async {
    final row = _rows![index];
    final packages = await _packagesOf(row.line.productId);
    if (!mounted) return;
    final choice = await _ask(row, packages, isNew: false);
    if (choice == null || !mounted) return;
    setState(() {
      final rows = [..._rows!];
      if (choice.qtyThousandths <= 0) {
        rows.removeAt(index);
      } else {
        rows[index] =
            _inPackage(row, choice.package, choice.qtyThousandths);
      }
      _rows = rows;
      _changed = true;
    });
  }

  Future<bool> _pickSupplier() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<Supplier>(
        builder: (_) => const SuppliersScreen(pick: true, withoutCash: true),
      ),
    );
    if (picked == null || !mounted) return false;
    setState(() {
      _changed = _changed || _supplier?.id != picked.id;
      _supplier = picked;
    });
    return true;
  }

  // ---- Saving -------------------------------------------------------------------------

  Future<void> _save({required bool send}) async {
    if (_saving) return;
    final rows = _rows;
    if (rows == null) return;
    final l10n = AppLocalizations.of(context);
    if (rows.isEmpty) return _say(l10n.ordErrEmpty);
    if (_supplier == null && !await _pickSupplier()) return;
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final orders = _container.read(orderRepositoryProvider);
    final client = _container.read(clientRuntimeProvider);
    final currency =
        _prices && _container.read(seesCostsProvider) ? _currency : null;
    setState(() => _saving = true);
    try {
      final id = await runSave<int>(
        context,
        what: 'order',
        () async {
          try {
            return await orders.save(
              supplierId: _supplier!.id,
              lines: [
                for (final row in rows)
                  row.line.copyWith(priceMinor: () => _priceOf(row, currency)),
              ],
              currencyCode: currency,
              note: _note.text,
            );
          } on PurchaseException catch (problem) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(purchaseProblemText(l10n, problem))),
              );
            return 0;
          }
        },
      );
      if (id == null || id == 0) return;
      _done = true;
      client?.pushNow();
      refreshOrders(_container);
      _container.invalidate(auditLogProvider);
      final order = await orders.order(id);
      if (!navigator.mounted) return;
      if (send) {
        unawaited(
          navigator.pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => OrderPaperScreen(orderId: id),
            ),
          ),
        );
        return;
      }
      navigator.pop();
      if (order != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                l10n.ordSaved(paperNo(l10n, order.seriesNo, order.seriesPrefix)),
              ),
            ),
          );
      }
    } finally {
      if (mounted && !_done) setState(() => _saving = false);
    }
  }

  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (_) => const OrderDiscardDialog(),
    );
    if (leave != true || !navigator.mounted) return;
    setState(() => _changed = false);
    navigator.pop();
  }

  // ---- The page -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final supplier = _supplier;
    final title =
        supplier == null ? l10n.ordNew : l10n.ordTo(supplier.name.trim());
    if (!ref.watch(licenseProvider).canRecordDebt) {
      return LicenseLockedScaffold(
        title: l10n.ordNew,
        action: LicensedAction.recordDebt,
      );
    }
    final absent = hubAbsentScreen(ref, l10n.ordNew);
    if (absent != null) return absent;
    final rows = _rows;
    if (rows == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.ordNew)),
        body: switch (_failed) {
          (final error, final stack) => LoadErrorView(error, stack),
          _ => const Center(child: CircularProgressIndicator()),
        },
      );
    }
    final costs = ref.watch(seesCostsProvider);
    final money = ref.watch(anyMoneyProvider);
    final currency = costs && _prices ? _currency : null;
    var sum = 0;
    for (final row in rows) {
      final price = _priceOf(row, currency);
      if (price != null) {
        sum += lineTotalMinor(
          unitPriceMinor: price,
          qtyThousandths: row.line.qtyThousandths,
        );
      }
    }
    final searching = _search.text.trim().isNotEmpty;

    final search = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('order-search'),
              controller: _search,
              focusNode: _searchFocus,
              onChanged: _typed,
              onSubmitted: _submit,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: l10n.purAddProduct,
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
            ),
          ),
          if (featureOn(Feature.barcode)) ...[
            const SizedBox(width: 8),
            IconButton.filled(
              key: const ValueKey('order-scan'),
              tooltip: l10n.scanBarcodeTitle,
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _scan,
            ),
          ],
        ],
      ),
    );

    final Widget page = searching
        ? ListView(
            key: const ValueKey('order-matches'),
            children: [
              for (final product in _matches)
                ListTile(
                  key: ValueKey('order-match-${product.id}'),
                  title: Text(product.name),
                  onTap: () => _queue(() => _add(product)),
                ),
              if (_matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(l10n.stkNotFound, textAlign: TextAlign.center),
                ),
            ],
          )
        : ListView.builder(
            key: const ValueKey('order-form'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: rows.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('order-supplier'),
                        leading: const Icon(Icons.local_shipping_outlined),
                        title: Text(
                          supplier == null
                              ? l10n.ordChooseSupplier
                              : supplierName(l10n, supplier),
                        ),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _pickSupplier,
                      ),
                    ),
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          l10n.ordEmpty,
                          key: const ValueKey('order-empty'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.outline),
                        ),
                      ),
                  ],
                );
              }
              if (index <= rows.length) {
                final row = rows[index - 1];
                return _RowTile(
                  key: ValueKey('order-line-${row.line.productId}'),
                  line: row.line,
                  why: row.why,
                  daysOut: _daysOut[row.line.productId] ?? 0,
                  locale: locale,
                  price: switch (_priceOf(row, currency)) {
                    final int price => money(price, currency!),
                    null => null,
                  },
                  onTap: () => _edit(index - 1),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Divider(),
                  if (costs)
                    SwitchListTile(
                      key: const ValueKey('order-prices'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(l10n.ordPrices),
                      subtitle: Text(l10n.ordPricesHint),
                      value: _prices,
                      onChanged: (on) => setState(() => _prices = on),
                    ),
                  if (currency != null && sum > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        children: [
                          Text(l10n.ordPaperTotal),
                          Text(
                            money(sum, currency),
                            key: const ValueKey('order-total'),
                            style: theme.textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('order-note'),
                    controller: _note,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 300,
                    onChanged: (_) {
                      if (!_changed) setState(() => _changed = true);
                    },
                    decoration: InputDecoration(
                      labelText: l10n.noteOptional,
                      counterText: '',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              );
            },
          );

    return PopScope(
      canPop: _done || !_saving && !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FoldingColumn(
          children: [
            search,
            Expanded(child: page),
            if (!searching)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('order-save'),
                          onPressed: _saving || rows.isEmpty
                              ? null
                              : () => _save(send: false),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(l10n.save),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          key: const ValueKey('order-send'),
                          onPressed: _saving || rows.isEmpty
                              ? null
                              : () => _save(send: true),
                          icon: const Icon(Icons.send),
                          label: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(l10n.ordSendPrint),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One product of the order, with the numbers it comes from.
class _RowTile extends StatelessWidget {
  const _RowTile({
    super.key,
    required this.line,
    required this.why,
    required this.daysOut,
    required this.locale,
    required this.price,
    required this.onTap,
  });

  final OrderLine line;
  final OrderSuggestion? why;
  final int daysOut;
  final String locale;
  final String? price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final why = this.why;
    String qty(int thousandths) =>
        stockQty(thousandths, line.baseUnitName, locale: locale);
    final facts = [
      if (line.packageFactorThousandths != null)
        l10n.stkIsInAll(qty(line.baseThousandths)),
      if (why != null) ...[
        if (why.counted) l10n.ordHave(qty(why.stockThousandths)),
        if (why.onTheWayThousandths > 0) l10n.ordWay(qty(why.onTheWayThousandths)),
        if (why.orderedThousandths > 0)
          l10n.ordOrdered(qty(why.orderedThousandths)),
        if (why.fillToThousandths > 0) l10n.ordFill(qty(why.fillToThousandths)),
        l10n.ordSold(qty(why.soldThousandths), l10n.daysCount(why.salesDays)),
      ],
      ?price,
    ];
    final notes = [
      if (why != null && !why.counted) l10n.stkNotCounted,
      if (why?.belowZero ?? false) l10n.ordBelow,
      if (why != null && daysOut > 0)
        l10n.ordOut(
          formatMinor(daysOut, decimals: 0, locale: locale),
          l10n.daysCount(orderSalesDays),
        ),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(line.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(facts.join(' · ')),
          for (final note in notes)
            Text(note, style: TextStyle(color: theme.colorScheme.error)),
        ],
      ),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.34,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            stockQty(line.qtyThousandths, line.unitName, locale: locale),
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// What an [OrderQtyDialog] pops; a quantity of 0 takes the product off.
class OrderQtyChoice {
  const OrderQtyChoice(this.qtyThousandths, this.package);

  final int qtyThousandths;

  /// What it is ordered in; null = the product's own unit.
  final ProductPackage? package;
}

/// "How many?" of one product of an order, in its unit or in a package.
class OrderQtyDialog extends ConsumerStatefulWidget {
  const OrderQtyDialog({
    super.key,
    required this.line,
    required this.packages,
    required this.units,
    required this.isNew,
  });

  final OrderLine line;
  final List<ProductPackage> packages;
  final Map<int, Unit> units;
  final bool isNew;

  @override
  ConsumerState<OrderQtyDialog> createState() => _OrderQtyDialogState();
}

class _OrderQtyDialogState extends ConsumerState<OrderQtyDialog> {
  late final _qty = TextEditingController(
    text: widget.line.qtyThousandths == 0
        ? ''
        : quantityToInputText(widget.line.qtyThousandths),
  );
  late ProductPackage? _package = widget.packages
      .where((package) => package.id == widget.line.packageId)
      .firstOrNull;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final qty = parseQuantityThousandths(_qty.text);
    if (qty == null || qty <= 0) {
      setState(() => _error = AppLocalizations.of(context).stkQtyInvalid);
      return;
    }
    Navigator.of(context).pop(OrderQtyChoice(qty, _package));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final base = widget.line.baseUnitName ?? '';
    String nameOf(ProductPackage package) =>
        widget.units[package.unitId]?.nameFor(locale) ?? '';
    final package = _package;
    return AlertDialog(
      key: const ValueKey('order-qty-dialog'),
      scrollable: true,
      title: Text(widget.line.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.packages.isNotEmpty) ...[
            Text(l10n.ordQtyIn, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  key: const ValueKey('order-unit-base'),
                  label: Text(base.isEmpty ? l10n.purPiece : base),
                  selected: package == null,
                  onSelected: (_) => setState(() => _package = null),
                ),
                for (final one in widget.packages)
                  ChoiceChip(
                    key: ValueKey('order-unit-${one.id}'),
                    label: Text(
                      '${nameOf(one)} '
                      '(${stockQty(one.factorThousandths, base, locale: locale)})',
                    ),
                    selected: package?.id == one.id,
                    onSelected: (_) => setState(() => _package = one),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          StockQtyField(
            key: const ValueKey('order-qty'),
            controller: _qty,
            label: l10n.stkHowMany,
            unitName: package == null ? base : nameOf(package),
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: _save,
          ),
        ],
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            key: const ValueKey('order-qty-remove'),
            onPressed: () =>
                Navigator.of(context).pop(const OrderQtyChoice(0, null)),
            child: Text(l10n.ordRemove),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('order-qty-ok'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "Leave without saving the order?" Pops true = leave.
class OrderDiscardDialog extends StatelessWidget {
  const OrderDiscardDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('order-discard-dialog'),
      scrollable: true,
      title: Text(l10n.ordDiscardTitle),
      content: Text(l10n.ordDiscardText),
      actions: [
        TextButton(
          key: const ValueKey('order-discard'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.ordDiscard),
        ),
        FilledButton(
          key: const ValueKey('order-stay'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.ordStay),
        ),
      ],
    );
  }
}
