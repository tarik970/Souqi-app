import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/licensing/license_status.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/widgets/hardware_keys.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/product_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';

import '../debts/debt_widgets.dart' show AmountField, DateRow, formatDay;
import '../hub_absence/hub_absence_gate.dart';
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import '../price_check/price_lookup.dart';
import '../products/product_form_screen.dart';
import '../products/products_providers.dart';
import '../returns/correction_claim.dart';
import '../sale/new_barcode_item_dialog.dart';
import '../sale/sale_providers.dart';
import '../stock/location_screens.dart' show PlaceDropdown;
import '../stock/stock_providers.dart';
import '../stock/stock_text.dart' show stockQty;
import '../sync/sync_providers.dart' show clientRuntimeProvider;
import '../users/authorize.dart';
import '../vouchers/code_scan_screen.dart';
import 'changed_costs_screen.dart';
import 'purchase_detail_screen.dart';
import 'purchase_dialogs.dart';
import 'purchase_line_screen.dart';
import 'purchase_providers.dart';
import 'purchase_text.dart';
import 'supplier_payment_fields.dart';
import 'suppliers_screen.dart';

/// Opens the page that receives goods — behind `receivePurchases`: an empty
/// one, the kept draft [draftId], or a new one from [supplierId].
Future<void> openPurchaseForm(
  BuildContext context, {
  int? supplierId,
  int? draftId,
  PurchaseDraft? draft,
}) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.receivePurchases)) return;
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => PurchaseFormScreen(
        supplierId: supplierId,
        draftId: draftId,
        draft: draft,
      ),
    ),
  );
}

/// RECEIVING GOODS (app 2.0.1, docs/inventory-design.md §8.2): who they come
/// from, the lines — scanned or searched —, discount, transport and tax,
/// what is paid now. "Receive" writes it all in one step, offline too.
///
/// THE DRAFT IS KEPT ON THIS PHONE with every change: a call, a dead battery
/// or "back" loses nothing. It is no stock and no debt until it is received.
///
/// A CORRECTION ([PurchaseDraft.correctsId]) is the same page with the old
/// lines in it; its [claim] is let go when it is not made after all. It is
/// kept as a draft like a delivery (app 2.0.2), with its reason: opened
/// again, it asks the main device's yes again first.
///
/// Whoever may not see costs gets no price fields at all: the purchase then
/// waits for its prices.
class PurchaseFormScreen extends ConsumerStatefulWidget {
  const PurchaseFormScreen({
    super.key,
    this.supplierId,
    this.draftId,
    this.draft,
    this.claim = InvoiceClaim.none,
    this.reason = '',
    this.anyway,
  });

  final int? supplierId;
  final int? draftId;
  final PurchaseDraft? draft;
  final InvoiceClaim claim;

  /// Why a purchase is corrected.
  final String reason;

  /// "Correct anyway" (app 2.0.5): a part of the purchase never arrived, and
  /// the owner allowed it with the PIN. Said at the top of the page, with
  /// what the whole purchase came to.
  final ({String? approvedBy, int oldTotalMinor})? anyway;

  @override
  ConsumerState<PurchaseFormScreen> createState() => _PurchaseFormScreenState();
}

class _PurchaseFormScreenState extends ConsumerState<PurchaseFormScreen>
    with WidgetsBindingObserver {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _docNo = TextEditingController();
  final _discount = TextEditingController();
  final _transport = TextEditingController();
  final _tax = TextEditingController();
  final _note = TextEditingController();
  PaymentInput _payment = PaymentInput();

  PurchaseDraft? _draft;
  Supplier? _supplier;
  late int? _draftId = widget.draftId;

  /// "Paid now" is open.
  bool _paidNow = false;

  /// The discount, transport, tax, note and dates are open.
  bool _more = false;
  bool _saving = false;
  bool _received = false;
  String? _paidError;
  String? _amountError;
  List<Product> _matches = const [];
  int _request = 0;

  /// Scans wait for each other.
  Future<void> _work = Future.value();

  /// Writing the draft: one after the other, the latest content last.
  Future<void> _keeping = Future.value();

  late final ProviderContainer _container;

  // A USB / Bluetooth scanner types the code and Enter — as on the counting
  // page: into the search box while no field has the focus.
  late final HardwareSearch _keys;

  bool get _isCorrection => _draft?.correctsId != null;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _keys = HardwareSearch(
      page: this,
      controller: _search,
      onSubmit: _submit,
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    final purchases = _container.read(purchaseRepositoryProvider);
    final suppliers = _container.read(supplierRepositoryProvider);
    // (The decimals of every amount on the page.)
    await _container.read(currenciesProvider.future);
    var draft = widget.draft;
    if (draft == null && widget.draftId != null) {
      draft = (await purchases.drafts())
          .where((kept) => kept.id == widget.draftId)
          .firstOrNull
          ?.draft;
    }
    final base = await _container.read(baseCurrencyProvider.future);
    final supplierId = draft?.supplierId ?? widget.supplierId;
    final supplier =
        supplierId == null ? null : await suppliers.byId(supplierId);
    draft ??= PurchaseDraft(
      supplierId: supplier?.id,
      currencyCode: supplier?.currencyCode ?? base.code,
      taxInCost: await _container.read(purchaseTaxInCostProvider.future),
    );
    if (!mounted) return;
    final money = _container.read(anyMoneyProvider);
    final code = draft.currencyCode;
    String typed(int minor) => minor == 0
        ? ''
        : minorToInputText(minor, decimals: money.decimals(code));
    _docNo.text = draft.supplierDocNo ?? '';
    _discount.text = typed(draft.discountMinor);
    _transport.text = typed(draft.transportMinor);
    _tax.text = typed(draft.taxMinor);
    _note.text = draft.note ?? '';
    final paid = draft.payment;
    if (paid != null) {
      _payment.dispose();
      _payment = PaymentInput(
        from: paid,
        decimals: money.decimals(code),
        paidDecimals: paid.paidCurrencyCode == null
            ? 0
            : money.decimals(paid.paidCurrencyCode!),
      );
    }
    setState(() {
      _draft = draft;
      _supplier = supplier;
      _paidNow = paid != null;
      _more = draft!.discountMinor != 0 ||
          draft.transportMinor != 0 ||
          draft.taxMinor != 0 ||
          (draft.note ?? '').isNotEmpty ||
          draft.dueAt != null;
    });
  }

  @override
  void dispose() {
    _keys.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (!_received) unawaited(widget.claim.letGo());
    _search.dispose();
    _searchFocus.dispose();
    _docNo.dispose();
    _discount.dispose();
    _transport.dispose();
    _tax.dispose();
    _note.dispose();
    _payment.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _keep();
  }

  // ---- The draft --------------------------------------------------------------

  int _amountOf(TextEditingController field) {
    final text = field.text.trim();
    if (text.isEmpty) return 0;
    return parseAmountMinor(
          text,
          decimals: ref.read(anyMoneyProvider).decimals(_draft!.currencyCode),
        ) ??
        0;
  }

  /// What the fields say, put into the draft.
  PurchaseDraft _collect() {
    final draft = _draft!.copyWith(
      supplierDocNo: () {
        final text = _docNo.text.trim();
        return text.isEmpty ? null : text;
      },
      discountMinor: _amountOf(_discount),
      transportMinor: _amountOf(_transport),
      taxMinor: _amountOf(_tax),
      note: () {
        final text = _note.text.trim();
        return text.isEmpty ? null : text;
      },
    );
    return draft.copyWith(payment: () => _paymentOf(draft));
  }

  PurchasePayment? _paymentOf(PurchaseDraft draft) {
    final money = ref.read(anyMoneyProvider);
    if (_supplier?.isCash ?? false) {
      final total = draft.totals.totalMinor;
      return total <= 0 ? null : _payment.payment(money, total);
    }
    if (!_paidNow) return null;
    final amount = _payment.amountMinor(money, draft.currencyCode);
    return amount == null || amount <= 0
        ? null
        : _payment.payment(money, amount);
  }

  void _change(PurchaseDraft Function(PurchaseDraft draft) change) {
    setState(() => _draft = change(_draft!));
    _keep();
  }

  /// Keeps what is typed on this phone — a correction too, with why it is
  /// corrected (app 2.0.2). An empty page leaves nothing.
  void _keep() {
    if (_draft == null || _received || _saving) return;
    var draft = _collect();
    if (_isCorrection && widget.reason.isNotEmpty) {
      draft = draft.copyWith(correctionReason: () => widget.reason);
    }
    final purchases = _container.read(purchaseRepositoryProvider);
    _keeping = _keeping.then((_) async {
      if (_received) return;
      if (draft.lines.isEmpty &&
          (draft.supplierDocNo ?? '').isEmpty &&
          (draft.note ?? '').isEmpty) {
        final id = _draftId;
        if (id != null) await purchases.deleteDraft(id);
        _draftId = null;
      } else {
        _draftId = await purchases.saveDraft(draft, id: _draftId);
      }
      _container.invalidate(purchaseDraftsProvider);
    }).catchError((Object error, StackTrace stack) {
      reportError(error, stack, context: 'purchase draft');
    });
  }

  // ---- Finding a product --------------------------------------------------------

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
    if (raw.trim().isEmpty) return;
    _queue(() => _look(raw));
  }

  void _queue(Future<void> Function() next) {
    _work = _work.then((_) => next()).catchError(
      (Object error, StackTrace stack) {
        reportError(error, stack, context: 'purchase line');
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
      case PriceLookupNotFound(:final query):
        final barcode = normalizeBarcode(query);
        if (RegExp(r'^\d{6,}$').hasMatch(barcode)) {
          await _unknown(barcode);
        } else {
          _say(AppLocalizations.of(context).stkNotFound);
        }
    }
  }

  /// The barcode belongs to nothing: a new product, or one the shop has.
  Future<void> _unknown(String barcode) async {
    final choice = await showDialog<BarcodeItemChoice>(
      context: context,
      builder: (_) => NewBarcodeItemDialog(barcode: barcode),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case LinkProductChoice(product: final picked):
        final product = await _link(picked, barcode);
        if (product != null && mounted) await _add(product);
      case NewProductChoice(:final name):
        await _newProduct(name, barcode: barcode);
    }
  }

  /// A product the shop did not have, made with the form every product is
  /// made with.
  Future<void> _newProduct(String name, {String? barcode}) async {
    final products = _container.read(productRepositoryProvider);
    final existing = await products.findByName(name);
    if (!mounted) return;
    if (existing != null) {
      final product =
          barcode == null ? existing : await _link(existing, barcode);
      if (product != null && mounted) await _add(product);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductFormScreen(newName: name, newBarcode: barcode),
      ),
    );
    final made = barcode == null
        ? await products.findByName(name)
        : await products.findByBarcode(barcode);
    if (made != null && mounted) await _add(made);
  }

  Future<Product?> _link(Product product, String barcode) async {
    final products = _container.read(productRepositoryProvider);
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
      if (replace != true) return product;
      await products.assignBarcode(product.id!, barcode, replace: true);
    }
    _container
      ..invalidate(productsListProvider)
      ..invalidate(favoriteProductsProvider);
    return products.getById(product.id!);
  }

  // ---- The lines ------------------------------------------------------------------

  Future<PurchaseLineFacts> _factsOf(int productId) async {
    final packages = featureOn(Feature.packages)
        ? await _container.read(pricingRepositoryProvider).packagesOf(productId)
        : const <ProductPackage>[];
    final units = await _container.read(unitMapProvider.future);
    // Where the goods go: the place chosen on the form (app 2.0.2), else
    // where this device sells from.
    final place = _draft?.locationId ??
        (await _container.read(stockPlaceProvider.future))?.id;
    final stock = place == null
        ? null
        : (await _container
            .read(stockRepositoryProvider)
            .stockOf([productId], locationId: place))[productId];
    return PurchaseLineFacts(
      packages: packages,
      units: units,
      // (A correction counts nothing: the shelf was asked the first time.)
      askShelf: stock != null && !stock.isCounted && !_isCorrection,
    );
  }

  /// [product] joins the delivery: its line opens, ready for the quantity.
  /// A product that is on it already opens the line it has.
  Future<void> _add(Product product, {int? packageId}) async {
    final draft = _draft;
    if (draft == null) return;
    _searchFocus.unfocus();
    _search.clear();
    setState(() => _matches = const []);
    final at = draft.lines.indexWhere(
      (line) =>
          line.productId == product.id &&
          (packageId == null || line.packageId == packageId),
    );
    if (at >= 0) return _edit(at);
    final locale = ref.read(appLocaleProvider).languageCode;
    final facts = await _factsOf(product.id!);
    if (!mounted) return;
    final package = facts.packages
        .where((package) => package.id == packageId)
        .firstOrNull;
    String? unit(int? id) => facts.units[id]?.nameFor(locale);
    final line = PurchaseLine(
      productId: product.id!,
      name: product.name,
      code: product.code,
      kind: product.kind,
      fromCodeStock: product.soldFromCodeStock,
      packageId: package?.id,
      packageFactorThousandths: package?.factorThousandths,
      unitName: unit(package?.unitId ?? product.unitId),
      baseUnitName: unit(product.unitId),
      qtyThousandths: 0,
    );
    await _openLine(line, facts, index: null);
  }

  Future<void> _edit(int index) async {
    final line = _draft!.lines[index];
    final facts = await _factsOf(line.productId);
    if (!mounted) return;
    await _openLine(line, facts, index: index);
  }

  Future<void> _openLine(
    PurchaseLine line,
    PurchaseLineFacts facts, {
    required int? index,
  }) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute<PurchaseLineResult>(
        builder: (_) => PurchaseLineScreen(
          line: line,
          currencyCode: _draft!.currencyCode,
          facts: facts,
          costs: ref.read(seesCostsProvider),
          isNew: index == null,
          canScan: index == null,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final edited = result.line;
    _change((draft) {
      final lines = [...draft.lines];
      if (index == null) {
        if (edited != null) lines.add(edited);
      } else if (edited == null) {
        lines.removeAt(index);
      } else {
        lines[index] = edited;
      }
      return draft.copyWith(lines: lines);
    });
    if (result.next) unawaited(_scan());
  }

  // ---- The head --------------------------------------------------------------------

  Future<void> _pickSupplier() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<Supplier>(
        builder: (_) => const SuppliersScreen(pick: true),
      ),
    );
    if (picked == null || !mounted) return;
    final usual = picked.currencyCode;
    setState(() {
      _supplier = picked;
      if (picked.isCash) _paidNow = false;
    });
    _change(
      (draft) => draft.copyWith(
        supplierId: () => picked.id,
        // Their usual currency, while no price is typed in another one.
        currencyCode: usual != null &&
                draft.lines.every((line) => line.priceMinor == null)
            ? usual
            : null,
      ),
    );
  }

  /// A delivery of another day is dated that day, at this time of the day.
  void _setDay(DateTime? day) {
    if (day == null) {
      _change((draft) => draft.copyWith(purchasedAt: () => null));
      return;
    }
    final now = ShopClock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final chosen = DateTime(day.year, day.month, day.day);
    _change(
      (draft) => draft.copyWith(
        purchasedAt: () => chosen == today
            ? null
            : DateTime(
                day.year,
                day.month,
                day.day,
                now.hour,
                now.minute,
                now.second,
              ),
      ),
    );
  }

  // ---- Receive -----------------------------------------------------------------------

  Future<void> _receive() async {
    if (_saving || _draft == null) return;
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    final supplier = _supplier;
    if (supplier == null) {
      final messenger = ScaffoldMessenger.of(context);
      _say(l10n.purChooseSupplier);
      await _pickSupplier();
      // (Chosen: the hint must not stay in front of "Receive".)
      messenger.removeCurrentSnackBar();
      return;
    }
    final draft = _draft = _collect();
    if (draft.lines.isEmpty) {
      _say(l10n.purErrNothing);
      return;
    }
    final money = ref.read(anyMoneyProvider);
    final costs = ref.read(seesCostsProvider);
    // "Paid now" that cannot be read is never dropped in silence.
    if (costs && (_paidNow || supplier.isCash)) {
      final amount = supplier.isCash
          ? draft.totals.totalMinor
          : _payment.amountMinor(money, draft.currencyCode);
      setState(() {
        _amountError = !supplier.isCash && (amount == null || amount <= 0)
            ? l10n.amountInvalid
            : null;
        _paidError = _payment.paidCurrencyCode != null &&
                _payment.paidMinor(money) == null
            ? l10n.amountInvalid
            : null;
      });
      if (_amountError != null || (_paidError != null && (amount ?? 0) > 0)) {
        return;
      }
    }
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final purchases = _container.read(purchaseRepositoryProvider);
    final client = _container.read(clientRuntimeProvider);
    setState(() => _saving = true);
    try {
      final number = draft.supplierDocNo;
      if (number != null) {
        final same = await purchases.sameDelivery(
          supplierId: supplier.id,
          supplierDocNo: number,
          exceptId: draft.correctsId,
        );
        if (!mounted) return;
        if (same != null) {
          final anyway = await showDialog<bool>(
            context: context,
            builder: (_) => SameDeliveryDialog(
              purchase: same,
              day: formatDay(same.purchasedAt, locale),
            ),
          );
          if (anyway != true || !mounted) return;
        }
      }
      // (What is still being written of the draft is written first.)
      await _keeping;
      if (!mounted) return;
      final id = await runSave<int>(
        context,
        what: 'purchase',
        () async {
          try {
            return await purchases.receive(
              draft,
              draftId: _draftId,
              correctionReason: widget.reason,
              anyway: widget.anyway != null,
              approvedBy: widget.anyway?.approvedBy,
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
      _received = true;
      client?.pushNow();
      refreshAfterPurchase(_container);
      final changed = costs && featureOn(Feature.profit)
          ? await purchases.changedCosts(id)
          : const <ChangedCost>[];
      if (!navigator.mounted) return;
      unawaited(
        navigator.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) =>
                PurchaseDetailScreen(purchaseId: id, justReceived: true),
          ),
        ),
      );
      if (changed.isNotEmpty) {
        unawaited(
          navigator.push(
            MaterialPageRoute<void>(
              builder: (_) => ChangedCostsScreen(purchaseId: id),
            ),
          ),
        );
      }
    } finally {
      if (mounted && !_received) setState(() => _saving = false);
    }
  }

  // ---- The page ----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final title = _isCorrection ? l10n.purCorrectTitle : l10n.purReceiveGoods;
    if (!ref.watch(licenseProvider).canRecordDebt) {
      return LicenseLockedScaffold(
        title: title,
        action: LicensedAction.recordDebt,
      );
    }
    final absent = hubAbsentScreen(ref, title);
    if (absent != null) return absent;
    final kept = _draft;
    if (kept == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final draft = _collect();
    final money = ref.watch(anyMoneyProvider);
    final costs = ref.watch(seesCostsProvider);
    final code = draft.currencyCode;
    final totals = draft.totals;
    final supplier = _supplier;
    final currencies = [
      for (final currency in ref.watch(sellableCurrenciesProvider))
        currency.code,
    ];

    final search = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('purchase-search'),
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
              key: const ValueKey('purchase-scan'),
              tooltip: l10n.scanBarcodeTitle,
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _scan,
            ),
          ],
        ],
      ),
    );

    final Widget page = _search.text.trim().isNotEmpty
        ? ListView(
            key: const ValueKey('purchase-matches'),
            children: [
              for (final product in _matches)
                ListTile(
                  key: ValueKey('purchase-match-${product.id}'),
                  title: Text(product.name),
                  onTap: () => _queue(() => _add(product)),
                ),
              ListTile(
                key: const ValueKey('purchase-new-product'),
                leading: Icon(Icons.add, color: theme.colorScheme.primary),
                title: Text(
                  l10n.purNewProduct(_search.text.trim()),
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
                onTap: () {
                  final name = _search.text.trim();
                  _search.clear();
                  setState(() => _matches = const []);
                  _queue(() => _newProduct(name));
                },
              ),
            ],
          )
        : ListView(
            key: const ValueKey('purchase-form'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (widget.anyway case final anyway?)
                Card(
                  key: const ValueKey('purchase-incomplete'),
                  margin: const EdgeInsets.only(bottom: 8),
                  color: theme.colorScheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      [
                        l10n.purAnywayIncomplete,
                        if (costs)
                          l10n.purAnywayOldTotal(
                            money(anyway.oldTotalMinor, code),
                          ),
                      ].join('\n'),
                      style: TextStyle(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const ValueKey('purchase-supplier'),
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: Text(
                    supplier == null
                        ? l10n.purChooseSupplier
                        : supplierName(l10n, supplier),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _pickSupplier,
                ),
              ),
              const SizedBox(height: 12),
              if (!(supplier?.isCash ?? false)) ...[
                TextField(
                  key: const ValueKey('purchase-doc-no'),
                  controller: _docNo,
                  maxLength: 60,
                  onChanged: (_) => _keep(),
                  decoration: InputDecoration(
                    labelText: l10n.purDocNo,
                    counterText: '',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (costs && currencies.length > 1) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(l10n.purCurrency),
                    for (final currency in currencies)
                      ChoiceChip(
                        key: ValueKey('purchase-currency-$currency'),
                        label: Text(currency),
                        selected: currency == code,
                        onSelected: (_) => _change(
                          (draft) => draft.copyWith(currencyCode: currency),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (draft.lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    l10n.purNoLines,
                    key: const ValueKey('purchase-no-lines'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                ),
              for (final (index, line) in draft.lines.indexed)
                _LineTile(
                  key: ValueKey('purchase-line-$index'),
                  line: line,
                  currencyCode: code,
                  costs: costs,
                  onTap: () => _edit(index),
                ),
              const Divider(),
              if (_isCorrection)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text(formatDay(draft.purchasedAt!, locale)),
                  subtitle: Text(l10n.purSameDay),
                )
              else
                DateRow(
                  key: const ValueKey('purchase-day'),
                  label: l10n.purDay,
                  value: draft.purchasedAt,
                  placeholder: l10n.purToday,
                  lastDate: ShopClock.now().toLocal(),
                  onChanged: _setDay,
                  onCleared: () => _setDay(null),
                ),
              // WHERE THE GOODS GO (app 2.0.2): a shop with several places
              // chooses; a correction keeps the place of the purchase.
              if (featureOn(Feature.multiLocation) && !_isCorrection) ...[
                const SizedBox(height: 8),
                PlaceDropdown(
                  key: const ValueKey('purchase-place'),
                  label: l10n.purPlace,
                  value: draft.locationId ??
                      ref.watch(stockPlaceProvider).value?.id,
                  onChanged: (id) =>
                      _change((d) => d.copyWith(locationId: () => id)),
                ),
              ],
              const SizedBox(height: 8),
              if (!_more)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('purchase-more'),
                    onPressed: () => setState(() => _more = true),
                    icon: const Icon(Icons.expand_more),
                    label: Text(
                      costs ? l10n.purMoreCosts : l10n.purMorePlain,
                      textAlign: TextAlign.start,
                    ),
                  ),
                )
              else
                ..._moreFields(l10n, theme, draft, money, costs),
              if (costs) ...[
                const SizedBox(height: 8),
                ..._totals(l10n, theme, draft, totals, money),
                const SizedBox(height: 8),
                if (supplier?.isCash ?? false)
                  SupplierPaymentFields(
                    key: const ValueKey('purchase-paid'),
                    input: _payment,
                    currencyCode: code,
                    amountFixedMinor: totals.totalMinor,
                    paidError: _paidError,
                    onChanged: () {
                      setState(() => _paidError = null);
                      _keep();
                    },
                  )
                else ...[
                  SwitchListTile(
                    key: const ValueKey('purchase-paid-now'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.purPaidNow),
                    subtitle: Text(l10n.purPaidNowHint),
                    value: _paidNow,
                    onChanged: (on) {
                      setState(() {
                        _paidNow = on;
                        _amountError = null;
                        _paidError = null;
                      });
                      _keep();
                    },
                  ),
                  if (_paidNow)
                    SupplierPaymentFields(
                      key: const ValueKey('purchase-paid'),
                      input: _payment,
                      currencyCode: code,
                      label: l10n.purPaidNow,
                      allMinor: totals.totalMinor,
                      allLabel: l10n.purAllOfIt,
                      amountError: _amountError,
                      paidError: _paidError,
                      onChanged: () {
                        setState(() {
                          _amountError = null;
                          _paidError = null;
                        });
                        _keep();
                      },
                    ),
                ],
              ],
            ],
          );

    return PopScope(
      canPop: !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _keep();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FoldingColumn(
          children: [
            search,
            Expanded(child: page),
            if (_search.text.trim().isEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      if (costs)
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              money(totals.totalMinor, code),
                              key: const ValueKey('purchase-total'),
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('purchase-receive'),
                          onPressed: _saving || draft.lines.isEmpty
                              ? null
                              : _receive,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _isCorrection
                                    ? l10n.purSaveCorrection
                                    : l10n.purReceive,
                              ),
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

  List<Widget> _moreFields(
    AppLocalizations l10n,
    ThemeData theme,
    PurchaseDraft draft,
    AnyMoney money,
    bool costs,
  ) {
    Widget amount(String key, TextEditingController field, String label) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AmountField(
            key: ValueKey(key),
            controller: field,
            label: label,
            currencyLabel: money.label(draft.currencyCode),
            onChanged: (_) {
              setState(() {});
              _keep();
            },
          ),
        );
    return [
      if (costs) ...[
        const SizedBox(height: 8),
        amount('purchase-discount', _discount, l10n.purDiscount),
        amount('purchase-transport', _transport, l10n.purTransport),
        if (draft.transportMinor > 0) ...[
          SwitchListTile(
            key: const ValueKey('purchase-transport-elsewhere'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.purTransportElsewhere),
            subtitle: Text(l10n.purTransportElsewhereHint),
            value: draft.transportElsewhere,
            onChanged: (on) => _change(
              (draft) => draft.copyWith(transportElsewhere: on),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              l10n.purNotAnExpense,
              key: const ValueKey('purchase-not-an-expense'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
        amount('purchase-tax', _tax, l10n.purTax),
        if (draft.taxMinor > 0)
          SwitchListTile(
            key: const ValueKey('purchase-tax-in-cost'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.purTaxInCost),
            subtitle: Text(l10n.purTaxInCostHint),
            value: draft.taxInCost,
            onChanged: (on) =>
                _change((draft) => draft.copyWith(taxInCost: on)),
          ),
      ],
      if (!(_supplier?.isCash ?? false)) ...[
        DateRow(
          key: const ValueKey('purchase-doc-day'),
          label: l10n.purDocDay,
          value: draft.supplierDocAt,
          placeholder: l10n.purNoDate,
          onChanged: (day) =>
              _change((draft) => draft.copyWith(supplierDocAt: () => day)),
          onCleared: () =>
              _change((draft) => draft.copyWith(supplierDocAt: () => null)),
        ),
        const SizedBox(height: 12),
        DateRow(
          key: const ValueKey('purchase-due'),
          label: l10n.dueDateLabel,
          value: draft.dueAt,
          placeholder: l10n.purNoDate,
          onChanged: (day) =>
              _change((draft) => draft.copyWith(dueAt: () => day)),
          onCleared: () =>
              _change((draft) => draft.copyWith(dueAt: () => null)),
        ),
        const SizedBox(height: 12),
      ],
      TextField(
        key: const ValueKey('purchase-note'),
        controller: _note,
        minLines: 1,
        maxLines: 3,
        onChanged: (_) => _keep(),
        decoration: InputDecoration(
          labelText: l10n.noteOptional,
          border: const OutlineInputBorder(),
        ),
      ),
    ];
  }

  List<Widget> _totals(
    AppLocalizations l10n,
    ThemeData theme,
    PurchaseDraft draft,
    PurchaseTotals totals,
    AnyMoney money,
  ) {
    final code = draft.currencyCode;
    Widget row(String label, int minor, {bool bold = false}) {
      final style = bold
          ? theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)
          : null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(label, style: style),
            Text(money(minor, code), style: style),
          ],
        ),
      );
    }

    return [
      if (totals.discountMinor > 0 ||
          totals.transportMinor > 0 ||
          totals.taxMinor > 0)
        row(l10n.subtotalLabel, totals.subtotalMinor),
      if (totals.discountMinor > 0)
        row(l10n.purDiscount, -totals.discountMinor),
      if (totals.transportMinor > 0 && !draft.transportElsewhere)
        row(l10n.purTransport, totals.transportMinor),
      if (totals.taxMinor > 0) row(l10n.purTax, totals.taxMinor),
      row(l10n.totalLabel, totals.totalMinor, bold: true),
      if (totals.transportMinor > 0 && draft.transportElsewhere)
        row(l10n.purTransportApart, totals.transportMinor),
      if (draft.pricesMissing && draft.lines.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            l10n.purSomePricesMissing,
            key: const ValueKey('purchase-prices-missing'),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
    ];
  }
}

/// One line of the delivery on the page.
class _LineTile extends ConsumerWidget {
  const _LineTile({
    super.key,
    required this.line,
    required this.currencyCode,
    required this.costs,
    required this.onTap,
  });

  final PurchaseLine line;
  final String currencyCode;
  final bool costs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final total = line.totalMinor;
    final price = line.unitPriceMinor;
    final facts = [
      [
        stockQty(line.qtyThousandths, line.unitName, locale: locale),
        if (costs && price != null) '× ${money.plain(price, currencyCode)}',
      ].join(' '),
      if (line.freeThousandths > 0)
        l10n.purFreeCount(
          stockQty(line.freeThousandths, line.unitName, locale: locale),
        ),
      if (line.packageFactorThousandths != null)
        l10n.stkIsInAll(
          stockQty(line.baseThousandths, line.baseUnitName, locale: locale),
        ),
      if (line.expiresAt case final day?)
        l10n.purExpiresOn(formatDay(day, locale)),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(line.name),
      subtitle: Text(facts.join(' · ')),
      trailing: !costs
          ? const Icon(Icons.edit_outlined)
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.36,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  total == null
                      ? l10n.purPriceMissing
                      : money(total, currencyCode),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: total == null ? theme.colorScheme.error : null,
                  ),
                ),
              ),
            ),
      onTap: onTap,
    );
  }
}
