import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../currencies/rate_text.dart';
import '../../core/logging/error_log.dart';
import '../../core/widgets/hardware_keys.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/licensing/license_status.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/security/code_cipher.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/bidi.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/hub_absence.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/voucher.dart';
import '../../data/repositories/product_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../archive/archive_providers.dart';
import '../customers/customer_picker_screen.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart';
import '../expenses/expense_form_screen.dart';
import '../hub_absence/hub_absence_gate.dart';
import '../invoice/cash_drawer.dart';
import '../invoice/invoice_providers.dart';
import '../invoice/invoice_text.dart' show formatBasisPoints;
import '../license/license_gate.dart';
import '../license/license_providers.dart';
import '../price_check/price_check_screen.dart';
import '../price_check/price_lookup.dart';
import '../products/cost_providers.dart';
import '../products/products_providers.dart';
import '../security/pin_dialogs.dart';
import '../settings/storage_providers.dart';
import '../shifts/sale_shift_gate.dart';
import '../stats/stats_providers.dart';
import '../stock/location_providers.dart' show placeName, stockPlacesProvider;
import '../stock/location_screens.dart' show TakeFromChip;
import '../stock/stock_providers.dart';
import '../stock/stock_text.dart';
import '../sync/removed_device.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/code_scan_screen.dart';
import '../vouchers/voucher_providers.dart';
import 'cash_received.dart';
import 'new_barcode_item_dialog.dart';
import 'discount_sheet.dart';
import 'payment_sheet.dart';
import 'quantity_sheet.dart';
import 'quick_item_sheet.dart';
import 'rates_sheet.dart';
import 'sale_invoice_screen.dart';
import 'sale_permissions.dart';
import 'sale_providers.dart';
import '../../core/format/region_format.dart';
import '../../data/sync/hub_restore.dart' show CardsAwaitedException;
import '../../data/sync/hub_change.dart' show CardsMovingException;
import '../year_archive/archive_sync_widgets.dart' show cardsWaitText;

/// The sale screen: favorites bar, search, cart, live total, save.
class SaleScreen extends ConsumerStatefulWidget {
  const SaleScreen({super.key});

  @override
  ConsumerState<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends ConsumerState<SaleScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  /// The search box is in the body of an upright phone and in the app bar of
  /// one held sideways (see [_SaleLayout]). This key is what lets it MOVE
  /// between the two when the phone is turned, instead of being built anew:
  /// its state, its focus and its keyboard go with it.
  final _searchBoxKey = GlobalKey(debugLabel: 'sale search box');
  bool _saving = false;

  // PERMISSIONS (app 1.3.0). A manager's PIN is being asked for (Save is
  // also what a keyboard's Enter reaches: never two dialogs), and the
  // discount a manager allowed for this sale.
  bool _authorizing = false;
  ApprovedDiscount? _approvedDiscount;

  @override
  void dispose() {
    _keys.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String get _locale => ref.read(appLocaleProvider).languageCode;

  CurrencyContext? get _ctx => ref.read(currencyContextProvider).value;

  /// Builds a cart line from a saved product, snapshotting its unit name.
  /// Awaits the unit table so the snapshot is never silently empty on the
  /// first sale after launch.
  ///
  /// WHOLESALE (price levels or packages on): the line is priced by the
  /// catalog for the sale's level and customer — and, with [packageId], sold
  /// by that package. [sheet] is that catalog when the caller already has it.
  Future<CartLine> _lineFor(
    Product product, {
    int qtyThousandths = 1000,
    int? packageId,
    SheetPricing? sheet,
  }) async {
    // Read before the await: `ref` must not be used once the screen may be
    // gone.
    final locale = _locale;
    final unitsFuture = ref.read(saleUnitsProvider.future);
    final sheetFuture = sheet != null || !wholesalePricingOn
        ? null
        : _sheetPricing(product.id);
    final units = await unitsFuture;
    final line = cartLineForProduct(
      product,
      unitName: units[product.unitId]?.nameFor(locale),
      qtyThousandths: qtyThousandths,
    );
    final priced = sheet ?? await sheetFuture;
    if (priced == null) return line;
    final package = priced.pricing.packageById(packageId);
    return pricedCartLine(
      line,
      pricing: priced.pricing,
      levels: priced.levels,
      levelId: priced.levelId,
      package: package,
      packageUnitName: priced.unitNames[package?.unitId],
      baseUnitName: priced.baseUnitName,
    );
  }

  /// WHOLESALE: what the catalog says about [productId] for this sale — its
  /// prices at the sale's level, the customer's special prices, its packages
  /// and their unit names. Null while price levels and packages are both
  /// off, for a typed item, and for a product that is gone.
  Future<SheetPricing?> _sheetPricing(int? productId) async {
    if (productId == null || !wholesalePricingOn) return null;
    final locale = _locale;
    final container = ProviderScope.containerOf(context, listen: false);
    final unitsFuture = ref.read(saleUnitsProvider.future);
    final priced = await salePricingFor(container, productId);
    if (priced == null) return null;
    final units = await unitsFuture;
    return SheetPricing(
      pricing: priced.pricing,
      levels: priced.levels,
      levelId: container.read(cartProvider).priceLevelId,
      baseUnitName: units[priced.pricing.baseUnitId]?.nameFor(locale),
      unitNames: {
        for (final package in priced.pricing.packages)
          package.unitId: units[package.unitId]?.nameFor(locale) ?? '',
      },
    );
  }

  /// Opens the customer picker (the quick search) and attaches what was
  /// picked — a customer, and their account when the row was an account —
  /// to this sale. Any sale can carry a customer, goods included.
  Future<void> _pickCustomer() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<SaleCustomer>(
        builder: (_) => const CustomerPickerScreen(),
      ),
    );
    if (picked == null || !mounted) return;
    ref.read(saleCustomerProvider.notifier).attach(picked);
  }

  /// "Type-to-sell": sells [name] as a new item. Opens the quantity sheet
  /// with the price empty and selected, quantity 1, the unit of the previous
  /// new item, kind GOODS, the base currency. The line goes straight into the
  /// cart; the product itself is only created when the invoice is saved.
  ///
  /// [barcode]: started from a barcode no product has ("new product with
  /// this barcode"): the product made on save gets it, and is saved even
  /// with "save new items" off — that is what the seller just asked for.
  Future<void> _startNewItem(String name, {String? barcode}) async {
    final settingsRepository = ref.read(settingsRepositoryProvider);
    final locale = _locale;
    // THE DUPLICATE GUARD, before a new item is started: the "+ Add" row can
    // be a keystroke behind the search, and "ارز" is the "أرز" that is
    // already a product — or already a new item of this very sale. Either
    // way the seller is selling THAT one again. (With a barcode the item
    // goes on as typed: the save gives an existing product its barcode.)
    if (barcode == null) {
      final repository = ref.read(productRepositoryProvider);
      final saved = await repository.findByName(name);
      if (!mounted) return;
      if (saved != null && saved.isActive) {
        await _tapProduct(saved);
        return;
      }
      final pending = pendingItemNamed(ref.read(cartProvider).lines, name);
      if (pending != null) {
        await _tapPending(pending);
        return;
      }
    }
    // All three are requested before the first await (see _lineFor).
    final (ctx, saleSettings, unit) = await (
      ref.read(currencyContextProvider.future),
      ref.read(saleSettingsProvider.future),
      ref.read(newItemUnitProvider.future),
    ).wait;
    if (!mounted) return;
    // PERMISSIONS (1.3.0): a price typed at the sale is "change price at
    // sale"; a product made with a barcode is "add products" (1.4.5). A
    // user who may is asked nothing — and one who may not add products
    // sells the item without it becoming a product.
    if (!await authorize(context, Permission.changePrice)) return;
    if (!mounted) return;
    // (SEVERAL DEVICES, 1.4.1: a client makes products like any other
    // device, by the same permission — its work goes up to the main
    // device. In a shop without users the main device can keep products
    // to itself: `SettingsKeys.countersCatalog`.)
    if (barcode != null && !await authorize(context, Permission.addProducts)) {
      return;
    }
    if (!mounted) return;
    final line = await _quantitySheet(
      line: CartLine(
        name: name,
        kind: ProductKind.goods,
        unitId: unit?.id,
        unitName: unit?.nameFor(locale),
        unitPriceMinor: 0,
        priceCurrencyCode: ctx.baseCode,
        qtyThousandths: 1000,
        saveAsProduct: barcode != null ||
            (saleSettings.saveNewItems &&
                userMay(context, Permission.addProducts)),
        barcode: barcode,
      ),
      startAtPrice: true,
      priceUnlocked: true,
    );
    if (line == null || !mounted) return;
    ref.read(cartProvider.notifier).add(line);
    _clearSearch();
    // Back to the search box: type the next item.
    _searchFocus.requestFocus();
    if (line.kind == ProductKind.goods && line.unitId != unit?.id) {
      await settingsRepository.setString(
        SettingsKeys.lastNewItemUnitId,
        '${line.unitId ?? 0}',
      );
      if (mounted) ref.invalidate(newItemUnitProvider);
    }
  }

  Future<void> _tapProduct(Product product) async {
    final sheet = wholesalePricingOn ? await _sheetPricing(product.id) : null;
    if (!mounted) return;
    final draft = await _lineFor(product, sheet: sheet);
    if (!mounted) return;
    final line = await _quantitySheet(line: draft, pricing: sheet);
    if (line == null || !mounted) return;
    ref.read(cartProvider.notifier).add(line);
    _clearSearch();
  }

  /// Sells more of [pending], a new item already in this sale (typed earlier,
  /// becoming a product on save): the sheet opens on one more of it with its
  /// price, unit and kind, and a line at the same price and unit folds into
  /// it — one product-to-be, one line.
  Future<void> _tapPending(CartLine pending) async {
    final line = await _quantitySheet(
      line: pending.copyWith(id: 0, qtyThousandths: 1000),
    );
    if (line == null || !mounted) return;
    ref.read(cartProvider.notifier).add(line);
    _clearSearch();
    _searchFocus.requestFocus();
  }

  Future<void> _editLine(CartLine line) async {
    final sheet = wholesalePricingOn
        ? await _sheetPricing(line.productId)
        : null;
    if (!mounted) return;
    final edited = await _quantitySheet(
      line: line,
      isEdit: true,
      pricing: sheet,
    );
    if (edited == null || !mounted) return;
    ref.read(cartProvider.notifier).replace(edited);
  }

  void _clearSearch() {
    _search.clear();
    ref.read(saleSearchProvider.notifier).clear();
  }

  /// Only digits (spaces and dashes aside): the text was meant as a code or
  /// came from a barcode scanner, not as the name of a new item.
  static final _digitsOnly = RegExp(r'^[0-9]+$');

  /// Enter on the search field picks the top row:
  /// - an exact code (or barcode) goes straight into the cart with quantity
  ///   1 — no sheet, no extra tap;
  /// - a product with exactly that name opens its quantity sheet;
  /// - anything else is a new item: the same as tapping "+ Add «text»".
  ///
  /// One exception: a number that matches no code is reported as an unknown
  /// code instead of becoming an item called "6221234567890" — a mistyped
  /// code or an unknown barcode must not start a new product. The "+ Add" row
  /// is still there to tap for a product that really is named with digits.
  Future<void> _submitSearch(String raw) async {
    if (raw.trim().isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(productRepositoryProvider);

    final byCode = await repository.getByExactCode(raw);
    if (!mounted) return;
    if (byCode != null) {
      await _addOne(byCode);
      return;
    }
    // The barcode of a PACKAGE: one carton, not one piece.
    if (await _sellPackageBarcode(raw) || !mounted) return;

    final results = await searchForSale(
      repository,
      raw,
      cart: ref.read(cartProvider).lines,
    );
    if (!mounted) return;
    final exact = results.exactMatch;
    if (exact != null) {
      await _tapProduct(exact);
      return;
    }
    final pending = results.pendingMatch;
    if (pending != null) {
      await _tapPending(pending);
      return;
    }
    // A put-away product's barcode, or the barcode of a new item of this
    // sale: sold, not asked about.
    if (await _sellKnownBarcode(results.query) || !mounted) return;
    if (_digitsOnly.hasMatch(normalizeCode(results.query))) {
      // A hardware scanner typed it, or a code was mistyped: never an item
      // by itself — but one tap makes it a new product with this barcode.
      final code = results.query;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.codeNotFound(isolateForRtl(l10n.localeName, code)),
            ),
            action: featureOn(Feature.barcode)
                ? SnackBarAction(
                    key: const ValueKey('code-not-found-new'),
                    label: l10n.newProductWithBarcode,
                    onPressed: () => _offerNewProduct(code),
                  )
                : null,
          ),
        );
      // Ready for the next scan.
      _searchFocus.requestFocus();
      return;
    }
    await _startNewItem(results.query);
  }

  /// A known code or barcode: straight into the cart with quantity 1.
  Future<void> _addOne(Product product) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final line = await _lineFor(product);
    if (!mounted) return;
    // No sheet on this path, so the stock check the sheet makes for a
    // card product is made here: one more must still be in stock — on a
    // device of a shop (app 1.4.2): among the cards THIS device holds.
    if (line.codeStock) {
      final locale = _locale;
      final stock = await ref.read(voucherAvailabilityProvider.future);
      if (!mounted) return;
      final have = stock[product.id] ?? 0;
      final wanted =
          (ref.read(cartProvider).codeStockQuantities[product.id] ?? 0) + 1;
      if (wanted > have) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                have == 0
                    ? cardStockOutText(l10n, product.name)
                    : cardStockShortText(
                        l10n,
                        product.name,
                        formatMinor(wanted, decimals: 0, locale: locale),
                        formatMinor(have, decimals: 0, locale: locale),
                      ),
              ),
            ),
          );
        return;
      }
    }
    ref.read(cartProvider.notifier).add(line);
    _clearSearch();
    _searchFocus.requestFocus();
  }

  /// The camera: a known barcode adds its product, an unknown one offers a
  /// new product with it (or a link to an existing one).
  Future<void> _scan() async {
    final repository = ref.read(productRepositoryProvider);
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    final product = await repository.getByExactCode(scanned);
    if (!mounted) return;
    if (product != null) {
      await _addOne(product);
      return;
    }
    if (await _sellPackageBarcode(scanned) || !mounted) return;
    if (!await _sellKnownBarcode(scanned)) {
      if (mounted) await _offerNewProduct(scanned);
    }
  }

  /// WHOLESALE: [raw] is the barcode of a PACKAGE (a carton has its own):
  /// one of that package goes straight into the cart, at the package's
  /// price for the sale's level — true when it was. Like any other known
  /// barcode, it brings a put-away product back.
  Future<bool> _sellPackageBarcode(String raw) async {
    if (!featureOn(Feature.packages)) return false;
    final products = ref.read(productRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final hit = await ref.read(pricingRepositoryProvider).packageByBarcode(raw);
    if (hit == null) return false;
    if (!mounted) return true;
    var product = hit.product;
    if (!product.isActive) {
      await products.setActive(product.id!, true);
      container
        ..invalidate(productsListProvider)
        ..invalidate(favoriteProductsProvider);
      if (!mounted) return true;
      product = product.copyWith(isActive: true);
    }
    final line = await _lineFor(product, packageId: hit.package.id);
    if (!mounted) return true;
    ref.read(cartProvider.notifier).add(line);
    _clearSearch();
    _searchFocus.requestFocus();
    return true;
  }

  /// A barcode that [ProductRepository.getByExactCode] did not find but the
  /// app still KNOWS, sold without asking anything — true when it was:
  ///
  /// - a product the shop put away (deactivated) carries it: scanning it to
  ///   sell it means the shop wants it back, so it is reactivated. (Asking
  ///   for a name here would make a second product that can never get the
  ///   barcode, and the next scan would ask again.)
  /// - a new item of THIS sale was started from it and is not saved yet:
  ///   one more of it.
  Future<bool> _sellKnownBarcode(String raw) async {
    final keys = barcodeLookupKeys(raw);
    if (keys.isEmpty) return false;
    for (final line in ref.read(cartProvider).lines) {
      if (line.createsProduct && keys.contains(line.barcode)) {
        ref
            .read(cartProvider.notifier)
            .add(line.copyWith(id: 0, qtyThousandths: 1000));
        _clearSearch();
        _searchFocus.requestFocus();
        return true;
      }
    }
    final repository = ref.read(productRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final hidden = await repository.findByBarcode(raw);
    if (hidden == null || !mounted) return false;
    if (!hidden.isActive) {
      await repository.setActive(hidden.id!, true);
      container
        ..invalidate(productsListProvider)
        ..invalidate(favoriteProductsProvider);
      if (!mounted) return true;
    }
    await _addOne(hidden.copyWith(isActive: true));
    return true;
  }

  /// "No product has this barcode": shows it big and asks what it is —
  /// a NEW product (its name, then the usual type-to-sell sheet, price
  /// first, with the barcode attached), or a LINK to a product the shop
  /// already has. Either way the barcode ends up on the product, so the
  /// next scan finds it:
  ///
  /// - a linked product, or a typed name that IS an existing product
  ///   ("Biscuits" when Biscuits exists), gets the barcode NOW — and when
  ///   it has a different one the seller is asked to replace it (a product
  ///   has one barcode; keeping both is not possible);
  /// - a typed name that is a new item already in this sale gets it on
  ///   that line; the product made on save carries it.
  Future<void> _offerNewProduct(String raw) async {
    if (!mounted) return;
    final barcode = normalizeBarcode(raw);
    if (barcode.isEmpty) return;
    final choice = await showDialog<BarcodeItemChoice>(
      context: context,
      builder: (_) => NewBarcodeItemDialog(barcode: barcode),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case LinkProductChoice(:final product):
        await _linkBarcode(product, barcode);
      case NewProductChoice(:final name):
        final repository = ref.read(productRepositoryProvider);
        final existing = await repository.findByName(name);
        if (!mounted) return;
        if (existing != null) {
          await _linkBarcode(existing, barcode);
          return;
        }
        final pending = pendingItemNamed(ref.read(cartProvider).lines, name);
        if (pending != null) {
          await _attachToPending(pending, barcode);
          return;
        }
        await _startNewItem(name, barcode: barcode);
    }
  }

  /// [barcode] onto [product], saved right away, then one of it into the
  /// cart. A product with another barcode asks first (Replace / Cancel).
  Future<void> _linkBarcode(Product product, String barcode) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(productRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    // A barcode onto a product is the product edited (1.3.0).
    if (!await authorize(context, Permission.manageProducts)) return;
    if (!mounted) return;
    var result = await repository.assignBarcode(product.id!, barcode);
    if (!mounted) return;
    if (result == BarcodeAssignResult.hasOther) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (_) => ReplaceBarcodeDialog(
          productName: product.name,
          oldBarcode: product.barcode ?? '',
          newBarcode: barcode,
        ),
      );
      if (replace != true || !mounted) return;
      result = await repository.assignBarcode(
        product.id!,
        barcode,
        replace: true,
      );
      if (!mounted) return;
    }
    switch (result) {
      case BarcodeAssignResult.takenByOther:
        final owner = await repository.barcodeOwner(barcode);
        if (!mounted) return;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                l10n.barcodeBelongsTo(
                  isolateForRtl(l10n.localeName, barcode),
                  owner?.name ?? '',
                ),
              ),
            ),
          );
        return;
      case BarcodeAssignResult.invalid || BarcodeAssignResult.hasOther:
        return;
      case BarcodeAssignResult.assigned || BarcodeAssignResult.alreadyThere:
        break;
    }
    // Selling it again means the shop wants it back.
    if (!product.isActive) await repository.setActive(product.id!, true);
    container
      ..invalidate(productsListProvider)
      ..invalidate(favoriteProductsProvider);
    if (!mounted) return;
    final saved = await repository.getById(product.id!);
    if (saved == null || !mounted) return;
    // No "saved" snack bar: it would sit over Save for seconds, and the
    // product opening for sale says enough.
    await _tapProduct(saved);
  }

  /// The name typed for an unknown barcode is a new item already in this
  /// sale: its lines get the barcode (asked first when they carry another),
  /// and the sheet opens on one more of it.
  Future<void> _attachToPending(CartLine pending, String barcode) async {
    final other = pending.barcode;
    if (other != null && other != barcode) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (_) => ReplaceBarcodeDialog(
          productName: pending.name,
          oldBarcode: other,
          newBarcode: barcode,
        ),
      );
      if (replace != true || !mounted) return;
    }
    final cart = ref.read(cartProvider.notifier);
    for (final line in ref.read(cartProvider).lines) {
      if (line.createsProduct && line.isSameName(pending.name)) {
        cart.replace(line.copyWith(barcode: () => barcode));
      }
    }
    await _tapPending(pending.copyWith(barcode: () => barcode));
  }

  // ---- Hardware barcode scanners ----------------------------------------
  //
  // A USB / Bluetooth scanner is a keyboard: it types the code and Enter.
  // With the search box focused that is simply `_submitSearch`. When the
  // focus is elsewhere (the seller tapped the cart, or nothing at all), what
  // is typed goes into the search box all the same, and Enter submits it.
  late final HardwareSearch _keys;

  /// A scan that came while the quantity sheet was open: the line on the
  /// sheet is in the cart, and now this code is sold like any other.
  String? _scannedOverSheet;

  void _afterSheet() {
    final code = _scannedOverSheet;
    _scannedOverSheet = null;
    if (code == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_submitSearch(code));
    });
  }

  /// The quantity sheet of [line]; what a scanner types into it is not a
  /// quantity but the next thing to sell ([_afterSheet]).
  Future<CartLine?> _quantitySheet({
    required CartLine line,
    bool isEdit = false,
    bool startAtPrice = false,
    bool priceUnlocked = false,
    SheetPricing? pricing,
  }) =>
      showQuantitySheet(
        context,
        line: line,
        isEdit: isEdit,
        startAtPrice: startAtPrice,
        priceUnlocked: priceUnlocked,
        pricing: pricing,
        onScan: (code) => _scannedOverSheet = code,
      ).whenComplete(_afterSheet);

  @override
  void initState() {
    super.initState();
    // The search text lives in a provider and outlives this screen; the box
    // is new each time. Without this it came back EMPTY over a list still
    // filtered by the old text — and the cart seemed to have vanished.
    _search.text = ref.read(saleSearchProvider);
    _keys = HardwareSearch(
      page: this,
      controller: _search,
      onChanged: ref.read(saleSearchProvider.notifier).set,
      onSubmit: _submitSearch,
    );
  }

  Future<void> _addQuickItem() async {
    // An amount typed at the sale: "change price at sale" (1.3.0).
    if (!await authorize(context, Permission.changePrice)) return;
    if (!mounted) return;
    final line = await showQuickItemSheet(context);
    if (line == null || !mounted) return;
    ref.read(cartProvider.notifier).add(line);
  }

  Future<void> _editDiscount() async {
    final result = await showDiscountSheet(context);
    if (result == null || !mounted) return;
    final discount = result.discount;
    // PERMISSIONS (1.3.0): within the role's maximum nothing is asked;
    // above it a manager whose own maximum covers it allows THIS discount.
    final ctx = _ctx;
    if (discount != null && !discount.isZero && ctx != null) {
      final cart = ref.read(cartProvider).withDiscount(discount);
      if (!await _mayDiscount(
        discount,
        computeCartTotals(cart, ctx),
        newlySet: true,
      )) {
        return;
      }
      if (!mounted) return;
    }
    ref.read(cartProvider.notifier).setDiscount(discount);
  }

  /// Whether the signed-in user may give [discount] on a sale that comes to
  /// [totals] — asking a manager when it is above their maximum (and
  /// remembering the answer for this sale, so Save does not ask again).
  /// [newlySet]: the discount was just typed — an answer given earlier (for
  /// a cart since emptied, perhaps) does not count for it.
  Future<bool> _mayDiscount(
    Discount discount,
    CartTotals totals, {
    bool newlySet = false,
  }) async {
    final session = ref.read(userSessionProvider);
    if (!session.multiUser) return true;
    final bp = discountBpOf(totals, discount);
    if (bp <= session.maxDiscountBp) return true;
    if (!newlySet && (_approvedDiscount?.covers(discount, bp) ?? false)) {
      return true;
    }
    final l10n = AppLocalizations.of(context);
    final ok = await authorize(
      context,
      Permission.discount,
      discountBp: bp,
      detail: l10n.gateDiscountDetail(formatBasisPoints(bp, locale: _locale)),
    );
    if (ok) _approvedDiscount = ApprovedDiscount(discount, bp);
    return ok;
  }

  /// THE PERMISSIONS OF A SALE (app 1.3.0), checked from what is in memory
  /// when Save is tapped. A user who may sell sees nothing of it — a cash
  /// sale is one tap — and neither does a shop without users. Whatever the
  /// role lacks is asked of a manager, one thing at a time.
  /// A manager allowed this sale to go on an account (the user may
  /// neither sell on credit nor take a part payment): the payment sheet
  /// asks nothing more.
  bool _creditApproved = false;

  Future<bool> _maySave(
    Cart cart,
    CartTotals totals,
    CurrencyContext ctx, {
    required bool credit,
  }) async {
    final session = ref.read(userSessionProvider);
    if (!session.multiUser) return true;
    if (_authorizing) return false;
    _authorizing = true;
    try {
      if (!await authorize(context, Permission.sell)) return false;
      if (!mounted) return false;
      // CREDIT AND PART PAYMENT ARE TWO PERMISSIONS (app 1.4.5): which of
      // them the sale needs is only known once the payment sheet is
      // answered, and the sheet asks for the one that is missing
      // (`PaymentSheet.mayCredit`). A user with NEITHER is asked here,
      // before the sheet opens — one manager's PIN for the sale.
      _creditApproved = false;
      if (credit &&
          !session.allowsAny(
            const [Permission.sellOnCredit, Permission.sellPartial],
          )) {
        if (!await authorize(context, Permission.sellOnCredit)) return false;
        _creditApproved = true;
      }
      if (!mounted) return false;
      final discount = cart.discount;
      if (discount != null &&
          !discount.isZero &&
          !await _mayDiscount(discount, totals)) {
        return false;
      }
      if (!mounted) return false;
      // Below cost: only where a cost is known, and only looked up for a
      // user who may not — everyone else goes straight on.
      if (featureOn(Feature.profit) &&
          !session.allows(Permission.sellBelowCost)) {
        final below = <String>[];
        for (final line in cart.lines) {
          final productId = line.productId;
          if (productId == null) continue;
          final cost = await ref.read(
            productCostProvider((
              productId: productId,
              packageId: line.packageId,
            )).future,
          );
          if (!mounted) return false;
          if (isLineBelowCost(line: line, cost: cost, ctx: ctx)) {
            below.add(line.name);
          }
        }
        if (below.isNotEmpty &&
            !await authorize(
              context,
              Permission.sellBelowCost,
              detail: below.take(3).join(' · '),
            )) {
          return false;
        }
      }
      return mounted;
    } finally {
      _authorizing = false;
    }
  }

  /// SELLING MORE THAN IN STOCK WHERE THE SHOP FORBIDS IT (app 2.0.0,
  /// design §9.2). One small read on this device, and only for a shop that
  /// chose "Forbid": everywhere else Save asks nothing and waits for
  /// nothing. With users, whoever may (or a manager's PIN) lets it through;
  /// without users the shop's PIN does — and a shop without a PIN cannot.
  Future<_StockAnswer> _stockAllows(Cart cart) async {
    const go = _StockAnswer(allowed: true);
    if (!featureOn(Feature.inventory)) return go;
    final l10n = AppLocalizations.of(context);
    final place = await ref.read(salePlaceProvider.future);
    if (!mounted) return const _StockAnswer(allowed: false);
    if (place == null) return go;
    // (A line may come from another place, with a rule of its own.)
    if (place.belowZero != BelowZero.forbid &&
        cart.lines.every((line) => line.locationId == null)) {
      return go;
    }
    final found = await saleShortages(
      ref.read(stockRepositoryProvider),
      cart.lines,
      here: place,
      rules: const {BelowZero.forbid},
    );
    final short = found.values.toSet();
    if (!mounted) return const _StockAnswer(allowed: false);
    if (short.isEmpty) return go;
    final items = [
      for (final item in short.take(3))
        l10n.stkShortLine(
          item.name,
          stockQty(item.haveThousandths, item.unitName, locale: _locale),
        ),
    ].join(' · ');
    if (ref.read(userSessionProvider).multiUser) {
      final by = await authorizeBy(
        context,
        Permission.sellBelowStock,
        detail: items,
      );
      return _StockAnswer(
        allowed: by != null && mounted,
        short: short.toList(),
        approvedByName: by?.approvedByName,
      );
    }
    if (!await ref.read(pinRepositoryProvider).isSet()) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.stkForbidden(items))));
      }
      return const _StockAnswer(allowed: false);
    }
    if (!mounted) return const _StockAnswer(allowed: false);
    final ok = await requirePin(context, reason: l10n.stkPinReason(items));
    return _StockAnswer(
      allowed: ok && mounted,
      short: short.toList(),
    );
  }

  Future<void> _confirmClear() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.clearCartTitle),
        content: Text(l10n.clearCartMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.clearCart),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      ref.read(cartProvider.notifier).clear();
    }
  }

  /// The extra currencies shown under the total: the very list the invoice
  /// settings screen edits (max 2). This shortcut ticks currencies in and out
  /// of that list one at a time — it never replaces the list, so a
  /// two-currency choice made in the settings survives a visit here.
  Future<void> _pickSecondaryTotals() {
    return showDialog<void>(
      context: context,
      builder: (_) => const _SecondaryTotalsDialog(),
    );
  }

  /// Saves the sale.
  ///
  /// SAVE IS ONE TAP: the main button saves the sale as PAID IN FULL at
  /// once — no sheet, nothing to choose — exactly as fast as before the debt
  /// ledger. [askPayment] is the secondary "Credit / Partial" button: it
  /// opens the payment sheet first, and what is not paid goes onto the
  /// customer's account.
  Future<void> _save({bool askPayment = false}) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // The catalog must be refreshed after the save even if this screen is
    // gone by then, so hold on to the container rather than to `ref`.
    final container = ProviderScope.containerOf(context, listen: false);
    final cart = ref.read(cartProvider);
    if (cart.isEmpty || _saving) return;
    final locale = _locale;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    var customer = featureOn(Feature.customers)
        ? ref.read(saleCustomerProvider)
        : null;
    // The button is already disabled for this; the check is repeated here
    // because Save is also what a hardware keyboard's Enter can reach.
    final blocker = ref.read(accountBlockerProvider);
    if (blocker != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.accountRequiredMessage(blocker.name))),
      );
      return;
    }
    final (ctx, saleSettings) = await (
      ref.read(currencyContextProvider.future),
      ref.read(saleSettingsProvider.future),
    ).wait;
    if (!mounted) return;
    // WHOLESALE: the level this sale was priced at goes onto the invoice,
    // by name, in the invoice's language. Nothing while price levels are off.
    PriceLevel? priceLevel;
    String? priceLevelName;
    if (featureOn(Feature.priceLevels)) {
      final (levels, invoiceSettings) = await (
        ref.read(priceLevelsProvider.future),
        ref.read(invoiceSettingsProvider.future),
      ).wait;
      if (!mounted) return;
      priceLevel = levels[effectiveLevelId(levels, cart.priceLevelId)];
      priceLevelName = priceLevel?.nameFor(invoiceSettings.language);
    }

    final totals = computeCartTotals(cart, ctx);
    if (totals.currenciesNeedingRate.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            l10n.rateNeeded(
              totals.currenciesNeedingRate.map((c) => c.code).join(', '),
            ),
          ),
        ),
      );
      return;
    }

    if (!await _maySave(cart, totals, ctx, credit: askPayment)) return;
    if (!mounted) return;
    final stock = await _stockAllows(cart);
    if (!stock.allowed || !mounted) return;

    // SHIFTS (1.3.0): nothing while they are off, and nothing — no question,
    // no wait — while a shift is open. Only with none open does the shop's
    // rule speak (see sale_shift_gate.dart).
    if (featureOn(Feature.shifts)) {
      if (!await ensureShiftForSale(context)) return;
      if (!mounted) return;
    }

    // THE DEBT LEDGER. Save: everything was paid, and the invoice says so.
    // "Credit / Partial": the sheet asks how much was paid, and the rest
    // goes onto the customer's account — a customer who can be picked in
    // the sheet. With the ledger off there is no payment at all.
    SalePayment? payment;
    if (featureOn(Feature.debt) && !askPayment) {
      payment = SalePayment(paidMinor: totals.totalMinor);
    } else if (featureOn(Feature.debt)) {
      final choice = await showModalBottomSheet<PaymentChoice>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => PaymentSheet(
          totals: totals,
          customer: customer,
          creditApproved: _creditApproved,
        ),
      );
      if (choice == null || !mounted) return;
      payment = choice.payment;
      final picked = choice.customer;
      if (picked != null && picked.customerId != customer?.customerId) {
        // Picked in the sheet: the sale now belongs to them — at the prices
        // on screen, the total the payment was just typed against.
        container
            .read(saleCustomerProvider.notifier)
            .attach(picked, reprice: false);
        customer = picked;
      }
    }

    setState(() => _saving = true);
    try {
      // One transaction: the invoice, the products created from typed items,
      // the prices the seller changed — and, for a renewal, the account's
      // last-renewal and next-due dates. The customer and the account go
      // onto the invoice as snapshots beside the links to the live records.
      final hasAccount =
          featureOn(Feature.accounts) && (customer?.hasAccount ?? false);
      final saved = await container
          .read(invoiceRepositoryProvider)
          .save(
            Invoice.fromCart(
              cart: cart,
              ctx: ctx,
              // Shop time: the date of a sale is the shop's, whichever
              // device made it (`ShopClock`).
              createdAt: ShopClock.now().toUtc(),
              // A catalog price moves only for someone who may change
              // product prices (1.3.0; a permission of its own since
              // 1.4.5); otherwise the price is this sale's. (A client too,
              // since 1.4.1: by the same permission.)
              updateProductPrices: saleSettings.updatePrices &&
                  container
                      .read(userSessionProvider)
                      .allows(Permission.editPrices),
              customerId: customer?.customerId,
              customerName: customer?.name,
              customerPhone: customer?.phone,
              accountId: hasAccount ? customer!.accountId : null,
              accountNumber: hasAccount ? customer!.accountNumber : null,
              accountProvider: hasAccount ? customer!.accountProvider : null,
              priceLevel: priceLevel,
              priceLevelName: priceLevelName,
              customerAddress: customer?.address,
            ),
            // …and what was not paid goes onto the customer's account, in
            // that same transaction.
            payment: payment,
            // "Take from" another place (app 2.0.2): this sale only.
            takeFrom: featureOn(Feature.multiLocation)
                ? container.read(saleTakeFromProvider)
                : null,
          );
      container.read(cartProvider.notifier).reset();
      container.read(saleTakeFromProvider.notifier).choose(null);
      _approvedDiscount = null;
      container.read(saleCustomerProvider.notifier).clear(reprice: false);
      // New products, new prices and new "most sold" numbers.
      container.invalidate(productsListProvider);
      container.invalidate(favoriteProductsProvider);
      // The archive, its summary line, the storage figures and the
      // statistics all count invoices, and they keep what they last loaded:
      // without this, an archive opened before the sale would not show it.
      container
        ..invalidate(archiveListProvider)
        ..invalidate(archiveRangeSummaryProvider)
        ..invalidate(storageStatsProvider)
        ..invalidate(statsReportProvider);
      // A new due date, a longer purchase history.
      if (customer != null) refreshCustomerData(container);
      // A new debt, a credit balance used.
      if (payment != null && customer != null) refreshDebtData(container);
      // Card codes left the stock with this sale.
      if (featureOn(Feature.vouchers)) refreshVoucherData(container);
      // GOODS LEFT THE STOCK (app 2.0.0): in the very transaction of the
      // sale. What a manager let through is kept in the audit log; a log
      // that cannot be written never undoes a sale that is already saved.
      if (featureOn(Feature.inventory)) {
        refreshStockData(container);
        if (stock.short.isNotEmpty) {
          unawaited(_logBelowStock(container, saved.id, stock));
        }
      }
      // THE CASH DRAWER (app 2.0.5): the sale is saved and nothing waits for
      // the printer. (Without a drawer in the printer's settings: nothing.)
      unawaited(
        openDrawerAfterSale(
          container,
          saved,
          paidNow: (payment?.paidMinor ?? saved.totalMinor) > 0,
          messenger: messenger,
          l10n: l10n,
        ),
      );
      if (!mounted) return;
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (_) => SaleInvoiceScreen(
            invoice: saved,
            packageOffer: hasAccount
                ? defaultPackageOfferFor(saved, customer)
                : null,
          ),
        ),
      );
    } on AccountRequiredException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.accountRequiredMessage(e.productName))),
      );
    } on InsufficientCodeStockException catch (e) {
      // Nothing was saved and no card left the stock. The counts on screen
      // were stale, or another sale got there first: read them again.
      refreshVoucherData(container);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e.available == 0
                ? cardStockOutText(l10n, e.productName)
                : cardStockShortText(
                    l10n,
                    e.productName,
                    number(e.requested),
                    number(e.available),
                  ),
          ),
        ),
      );
    } on CodeQuantityException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.codeStockWholeCards(e.productName))),
      );
    } on CardsAwaitedException catch (e) {
      // THE MAIN DEVICE WAS RESTORED (1.4.3): no card until the devices
      // have brought the cards' sales back. Nothing was saved.
      messenger.showSnackBar(
        SnackBar(content: Text(cardsWaitText(l10n, e.devices))),
      );
    } on CardsMovingException catch (e) {
      // THE MAIN DEVICE IS MOVING, OR WAS REPLACED (1.4.3): its cards go to
      // the new main device. Nothing was saved.
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.hubmCardsWait(e.device))),
      );
    } on CodeUnreadableException {
      messenger.showSnackBar(SnackBar(content: Text(l10n.codeStockUnreadable)));
    } on CreditLimitExceededException {
      // The sheet warns and asks before it gets this far; this is the rule
      // itself, for a balance that changed in between. Nothing was saved.
      refreshDebtData(container);
      messenger.showSnackBar(SnackBar(content: Text(l10n.creditLimitBlocked)));
    } on DebtCustomerRequiredException {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.customerRequiredForDebt)),
      );
    } on InvalidSalePaymentException {
      messenger.showSnackBar(SnackBar(content: Text(l10n.partialInvalid)));
    } on CreditOfflineApprovalException {
      // SEVERAL DEVICES (1.4.1): the shop wants a manager to allow a sale
      // on credit while this device is out of touch. The sheet asks before
      // it gets this far; this is the rule itself, for a device that went
      // out of touch in between. Nothing was saved.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.creditOfflineApprovalNotice)),
        );
    } on HubAbsentException catch (e) {
      // SEVERAL DEVICES (1.4.1): this device has not met the main device
      // for too long and stopped selling since this screen was built.
      // Nothing was saved; the cart stays as it is.
      container.invalidate(hubAbsenceProvider);
      if (mounted) await showHubAbsent(context, absence: e.absence);
    } on LicenseRequiredException catch (e) {
      // The trial ran out, or the license expired, since this screen was
      // built: the repository refused, and nothing was saved. The cart
      // stays as it is.
      if (mounted) await showLicenseNeeded(context, e.action);
    } on Object catch (error, stack) {
      // SEVERAL DEVICES (1.4a): this device is a client and the sale needs
      // the Hub — on credit, a renewal, cards from stock. Nothing was
      // saved, the cart is as it was, and the seller is told WHY in plain
      // words: never "could not be saved", never a line in the error log.
      if (isDeviceRefusal(error)) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(deviceRefusalText(l10n, error))),
          );
        return;
      }
      // ANYTHING ELSE — the storage is full, the database did not answer:
      // the transaction rolled back, nothing was saved and the cart is as
      // it was. Said out loud; a Save that does nothing is the one thing a
      // seller cannot work with.
      reportError(error, stack, context: 'sale save');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.saleSaveFailed)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final cart = ref.watch(cartProvider);
    final totals = ref.watch(cartTotalsProvider);
    final query = ref.watch(saleSearchProvider).trim();
    final sellable = ref.watch(sellableCurrenciesProvider);
    final allCurrencies = ref.watch(currenciesProvider).value ?? const [];
    final customer = featureOn(Feature.customers)
        ? ref.watch(saleCustomerProvider)
        : null;
    final accountBlocker = ref.watch(accountBlockerProvider);
    final codeShortage = ref.watch(codeStockShortageProvider);

    // The keyboard is up — on this screen that means the seller is typing in
    // the search box. On a small phone the favorites bar, the search box and
    // the full totals panel together are then taller than what is left of the
    // screen, and the Column overflowed ("BOTTOM OVERFLOWED BY 41 PIXELS").
    // None of that is what the seller is looking at while typing, so the
    // favorites bar goes away and the panel shrinks to a one-line total,
    // leaving the results (or the cart) as the only flexible part.
    //
    // The inset is read HERE, above the Scaffold: the Scaffold hides it from
    // its own body (that is how it makes room for the keyboard). Focus is
    // deliberately not part of the test — the space is gone whenever the
    // keyboard is up, including while a sheet with a field is open over this
    // screen.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    // THE SMALLEST PHONES at a large system font: the favorites bar, the
    // search box and the totals panel leave the cart list next to no room.
    // There the bar folds away while the cart has something in it (the
    // search box still finds every product) and comes back with an empty
    // cart. Every other phone keeps the layout it always had.
    final roomForFavorites = !(isCrampedSalePhone(context) && cart.isNotEmpty);

    // NOT LICENSED (the trial is over, the license expired): there is no
    // selling. Every way into a sale ends here — the home tile, a renewal,
    // "New sale" — so this is where it is said, with the way to activate.
    if (!ref.watch(licenseProvider).canSell) {
      return LicenseLockedScaffold(
        title: l10n.navSale,
        action: LicensedAction.sell,
      );
    }
    // SEVERAL DEVICES (1.4.1): a client that has not met the main device
    // for longer than the shop allows does not sell either — said here the
    // same way, with the Owner's way on. (Read once when the app starts;
    // while it is not known yet the screen sells, and the repository is
    // what refuses.)
    final absence = DeviceGate.isClient
        ? ref.watch(hubAbsenceProvider).value
        : null;
    if (absence != null && absence.blocked) {
      return HubAbsentScaffold(title: l10n.navSale, absence: absence);
    }

    // Read here so the menu knows it the first time it opens.
    ref.watch(priceCheckEnabledProvider);
    final drawer = ref.watch(
      invoiceSettingsProvider.select((s) => s.value?.canOpenDrawer ?? false),
    );

    // A PHONE HELD SIDEWAYS (app 1.4.5) has a layout of its own — see
    // [_SaleLayout]. Upright, everything below is what it always was.
    final sideways = isSidewaysPhone(context);
    // ONE search box, wherever it is shown: under the favorites of an upright
    // phone, in the app bar of one held sideways. The key moves it — with
    // its state, its focus and its keyboard — when the phone is turned.
    final searchBox = KeyedSubtree(
      key: _searchBoxKey,
      child: TextField(
        key: const ValueKey('sale-search-field'),
        controller: _search,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.done,
        onChanged: ref.read(saleSearchProvider.notifier).set,
        onSubmitted: _submitSearch,
        decoration: InputDecoration(
          hintText: l10n.saleSearchHint,
          prefixIcon: const Icon(Icons.search),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _clearSearch,
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            // In the app bar: a light box on the bar's green, no outline.
            borderSide: sideways ? BorderSide.none : const BorderSide(),
          ),
          isDense: true,
          filled: sideways ? true : null,
          fillColor: sideways ? Theme.of(context).colorScheme.surface : null,
          // The app bar is 56 dp high whatever the system font.
          contentPadding: sideways
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
              : null,
        ),
      ),
    );
    final favorites = _FavoritesSlot(
      // Sideways the favorites are the head of the cart's own list: they
      // take nothing from it, so they never have to fold away.
      collapsed: typing || (!sideways && !roomForFavorites),
      onTap: _tapProduct,
    );

    return Scaffold(
      appBar: AppBar(
        title: sideways ? searchBox : Text(l10n.navSale),
        actions: [
          if (featureOn(Feature.barcode))
            IconButton(
              key: const ValueKey('sale-scan'),
              tooltip: l10n.scanBarcodeTitle,
              icon: const Icon(Icons.qr_code_scanner),
              onPressed: _scan,
            ),
          PopupMenuButton<void>(
            itemBuilder: (context) => [
              PopupMenuItem<void>(
                onTap: _addQuickItem,
                child: Text(l10n.quickItemTitle),
              ),
              // Price check (app 1.2.0), once the shop turned it on: the
              // prices of a product for this sale's customer and level.
              // Nothing is sold and the cart is not touched.
              if (ref.read(priceCheckEnabledProvider).value ?? false)
                PopupMenuItem<void>(
                  key: const ValueKey('sale-menu-price-check'),
                  onTap: () => openPriceCheck(this.context, forSale: true),
                  child: Text(l10n.priceCheckTitle),
                ),
              if (featureOn(Feature.multiCurrency))
                PopupMenuItem<void>(
                  onTap: _pickSecondaryTotals,
                  child: Text(l10n.secondaryTotalTitle),
                ),
              // Record an expense (app 1.2.0, with the profit reports on):
              // the seller who just paid something from the drawer writes
              // it down without leaving the sale. The cart is not touched.
              // (On a client too, since 1.4.1: it goes up to the main
              // device with the rest of its work.)
              if (featureOn(Feature.profit))
                PopupMenuItem<void>(
                  key: const ValueKey('sale-menu-expense'),
                  onTap: () async {
                    final navigator = Navigator.of(this.context);
                    if (!await authorize(
                      this.context,
                      Permission.expenses,
                    )) {
                      return;
                    }
                    if (!navigator.mounted) return;
                    await navigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ExpenseFormScreen(),
                      ),
                    );
                  },
                  child: Text(l10n.expenseRecordMenu),
                ),
              if (drawer)
                PopupMenuItem<void>(
                  key: const ValueKey('sale-menu-drawer'),
                  onTap: () => openDrawerByHand(this.context),
                  child: Text(l10n.drwOpenNow),
                ),
              if (cart.isNotEmpty)
                PopupMenuItem<void>(
                  onTap: _confirmClear,
                  child: Text(l10n.clearCart),
                ),
            ],
          ),
        ],
      ),
      // FOUR FIXED SLOTS, in this order, in BOTH layouts.
      //
      // The slots never appear, disappear or change widget type as the
      // keyboard comes and goes: a Column matches its old elements to its new
      // children BY POSITION, so dropping the favorites bar out of the list
      // used to shift the search field up one index, onto an element of a
      // different type. Flutter then threw that element away and built a new
      // TextField: its state went with it, its input connection closed, the
      // keyboard dropped, `typing` went back to false and the whole thing
      // flipped back — a loop that made the field impossible to type in on a
      // phone. Each slot now collapses or swaps its own contents instead.
      //
      // The last two slots share what is left under the search box
      // (`_CartAndTotals`): the totals panel is never taller than that, so a
      // panel grown past it — a customer, a price level, two currencies and
      // the rate shortcut each on a line of their own at a large system font
      // on a small phone — scrolls its top lines instead of pushing Save
      // under the navigation bar.
      //
      // (The column itself is built by `_SaleLayout` from these same
      // widgets — and so is the layout of a phone held sideways.)
      body: _SaleLayout(
        sideways: sideways,
        typing: typing,
        banners: [
          // A fixed slot too, before the four: "no shift is open" while
          // shifts are on and none is — no height in every other case.
          SaleShiftBanner(collapsed: typing),
          // A fixed slot as well: the countdown of a client that will stop
          // selling within three days unless it meets the main device — no
          // height on every other device, on every other day, once it was
          // closed for the day, and while the keyboard is up.
          HubAbsenceBanner(flat: true, collapsed: typing),
          // A phone the main device removed (app 1.4.3): it sells nothing
          // more, and says so before anyone tries — no height elsewhere.
          RemovedDeviceBanner(flat: true, collapsed: typing),
        ],
        // Upright: the slot above the search box. Sideways: the head of the
        // cart's list (below).
        favorites: sideways ? null : favorites,
        // Upright: the slot under the favorites. Sideways it is in the app
        // bar (above) and not here.
        search: sideways ? null : searchBox,
        list: (rowWidth) => query.isEmpty
            ? _CartList(
                totals: totals,
                onEdit: _editLine,
                header: sideways ? favorites : null,
                rowWidth: rowWidth,
              )
            : _SearchResults(
                // Sideways with the keyboard up the results have 80 dp.
                compact: sideways && typing,
                onTap: _tapProduct,
                onPendingTap: _tapPending,
                onAddNew: _startNewItem,
              ),
        totals: _TotalsSlot(
          compact: typing,
          compactBuilder: (_) =>
              _CompactTotalBar(totals: totals, locale: locale),
          fullBuilder: (_) => _TotalsPanel(
            side: sideways,
            totals: totals,
            cart: cart,
            locale: locale,
            sellable: sellable,
            saving: _saving,
            onCurrencyChanged: (code) =>
                ref.read(cartProvider.notifier).setInvoiceCurrency(code),
            onUpdateRate: () async {
              final base = _ctx?.baseCode;
              if (base == null) return;
              await openRatesQuickAction(
                context,
                baseCode: base,
                currencies: allCurrencies,
              );
            },
            onDiscount: _editDiscount,
            onSave: _save,
            // (A client too, since 1.4.1: its credit sales go up
            // to the main device.)
            onCredit: featureOn(Feature.debt)
                ? () => _save(askPayment: true)
                : null,
            showCashReceived:
                ref.watch(saleSettingsProvider).value?.cashReceivedField ??
                false,
            customer: customer,
            accountBlocker: accountBlocker,
            codeShortage: codeShortage,
            onPickCustomer: _pickCustomer,
            onRemoveCustomer: ref.read(saleCustomerProvider.notifier).clear,
          ),
        ),
      ),
    );
  }
}

/// THE SALE SCREEN'S BODY, upright and sideways, from the same widgets.
///
/// UPRIGHT it is the column it always was — the banners, the favorites bar,
/// the search box, then the cart (or the search results) over the totals
/// panel — with every slot at the index it always had (see the note where
/// it is built: the search box must not change its place in that column).
///
/// A PHONE HELD SIDEWAYS (app 1.4.5, [isSidewaysPhone]) is 360 dp high, and
/// of those the status bar and the app bar take 80: under the favorites
/// bar, the search box and the totals panel the cart was left NO height —
/// it could not be scrolled, on any phone. Sideways the screen is two
/// panes instead:
///
///   * the search box is in the APP BAR (the screen builds it there), so the
///     body keeps its whole height — and with the keyboard up, when 80 dp
///     are all that is left, they are the results';
///   * the LIST side: the banners, then ONE list of the favorites bar and
///     the cart under it — the bar scrolls away with the first lines and
///     the cart then has the whole height — or the search results;
///   * the TOTALS side, a fixed width over the whole height: the panel's
///     lines scroll, Save is pinned at its foot ([_PanelLayout]). While the
///     keyboard is up it is the one-line total, as upright.
///
/// Whatever the window, nothing here can overflow: under [minHeight] the two
/// panes keep that height and the body scrolls as a whole.
class _SaleLayout extends StatelessWidget {
  const _SaleLayout({
    required this.sideways,
    required this.typing,
    required this.banners,
    required this.favorites,
    required this.search,
    required this.list,
    required this.totals,
  });

  final bool sideways;

  /// The keyboard is up.
  final bool typing;

  /// The strips above everything: each has no height while it has nothing
  /// to say.
  final List<Widget> banners;

  /// Null sideways: the favorites are then the head of the cart's list.
  final Widget? favorites;

  /// Null sideways: the search box is then in the app bar.
  final Widget? search;

  /// The cart, or the search results — for the width its rows are given
  /// where that is not the window's (null upright: the whole window).
  final Widget Function(double? rowWidth) list;
  final Widget totals;

  /// The width of the totals pane in a body [width] wide: about two fifths,
  /// never narrower than its buttons need nor wider than it has use for.
  static double panelWidth(double width) =>
      (width * 0.42).clamp(250.0, 340.0).toDouble();

  /// The least height the two panes are given: Save, the total and a line
  /// to scroll above them — or, while typing, the one-line total.
  static double minHeight(BuildContext context, {required bool typing}) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return typing ? 28 + 28 * scale : 110 + 70 * scale;
  }

  @override
  Widget build(BuildContext context) {
    if (!sideways) {
      return Column(
        children: [
          ...banners,
          favorites!,
          Padding(
            key: const ValueKey('sale-search'),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: search,
          ),
          Expanded(child: _CartAndTotals(list: list(null), totals: totals)),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, body) {
        final floor = minHeight(context, typing: typing);
        final height = math.max(body.maxHeight, floor);
        final panel = panelWidth(body.maxWidth);
        return SingleChildScrollView(
          key: const ValueKey('sale-sideways'),
          // Scrolls only in a window too short for the panes themselves.
          physics: body.maxHeight >= floor
              ? const NeverScrollableScrollPhysics()
              : null,
          child: SizedBox(
            height: height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  // The list reaches the bottom of the window: its last
                  // line stays above the phone's gesture bar.
                  child: SafeArea(
                    top: false,
                    left: false,
                    right: false,
                    child: Column(
                      children: [
                        // At most half the pane, whatever the banners say.
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: height / 2),
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: banners,
                            ),
                          ),
                        ),
                        Expanded(child: list(body.maxWidth - panel)),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: panel,
                  // The one-line total sits at the top of its pane, beside
                  // the first result; the full panel fills the pane (its
                  // own column is as tall as it is allowed to be).
                  child: Align(alignment: Alignment.topCenter, child: totals),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The cart (or the search results) over the totals: the list takes what the
/// totals leave, and the totals are held to the height of the two together.
/// With room to spare — every phone at the ordinary font — this is the plain
/// column it always was.
class _CartAndTotals extends StatelessWidget {
  const _CartAndTotals({required this.list, required this.totals});

  final Widget list;
  final Widget totals;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(child: list),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight),
          child: totals,
        ),
      ],
    ),
  );
}

/// A phone with less than [crampedSaleHeight] of height between the system
/// bars, at a system font of [crampedSaleTextScale] or more — the sale
/// screen's favorites bar then gives way to the cart (see the sale screen).
/// The system bars are measured as the phone has them, with or without the
/// keyboard, so the answer does not flip while typing.
bool isCrampedSalePhone(BuildContext context) {
  final padding = MediaQuery.viewPaddingOf(context);
  final height =
      MediaQuery.sizeOf(context).height - padding.top - padding.bottom;
  return height < crampedSaleHeight &&
      MediaQuery.textScalerOf(context).scale(1) >= crampedSaleTextScale;
}

/// Whether [text] in [style], at the phone's font size, is at most
/// [maxWidth] wide on one line.
bool _fitsWidth(
  BuildContext context,
  String text,
  TextStyle? style,
  double maxWidth,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final fits = painter.width <= maxWidth;
  painter.dispose();
  return fits;
}

/// See [isCrampedSalePhone].
const double crampedSaleHeight = 640;
const double crampedSaleTextScale = 1.2;

/// The favorites bar's slot: always the Column's first child, empty while the
/// keyboard is up. Collapsing it here instead of leaving it out of the
/// children list is what keeps the search field below it on the same index —
/// see the note on the Column.
class _FavoritesSlot extends StatelessWidget {
  const _FavoritesSlot({required this.collapsed, required this.onTap});

  final bool collapsed;
  final ValueChanged<Product> onTap;

  @override
  Widget build(BuildContext context) =>
      collapsed ? const SizedBox.shrink() : _FavoritesBar(onTap: onTap);
}

/// The totals slot: the full panel, or the one-line total that leaves the
/// keyboard room. One stable child of the Column either way; the builders
/// keep the panel that is not shown from being built at all.
class _TotalsSlot extends StatelessWidget {
  const _TotalsSlot({
    required this.compact,
    required this.compactBuilder,
    required this.fullBuilder,
  });

  final bool compact;
  final WidgetBuilder compactBuilder;
  final WidgetBuilder fullBuilder;

  @override
  Widget build(BuildContext context) =>
      compact ? compactBuilder(context) : fullBuilder(context);
}

/// Large one-tap buttons for favorite products.
class _FavoritesBar extends ConsumerWidget {
  const _FavoritesBar({required this.onTap});

  final ValueChanged<Product> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final favorites = ref.watch(favoriteProductsProvider).value;
    final currencies = ref.watch(currencyContextProvider).value;
    final stock = ref.watch(voucherAvailabilityProvider).value;
    // WHOLESALE: at a level above Retail (or with a customer's special
    // prices) each button shows the price a tap will sell it at.
    final book = ref.watch(saleListPricesProvider).value;
    // The bar is one fixed-height row, so a large system font has to grow it
    // — otherwise the name and the price inside a button overflow it.
    final height = MediaQuery.textScalerOf(context)
        .scale(96)
        .clamp(96.0, 160.0);

    if (favorites == null) {
      return SizedBox(height: height);
    }
    if (favorites.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          children: [
            Icon(Icons.star_border, color: theme.colorScheme.outline),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.saleFavoritesHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        itemCount: favorites.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final product = favorites[index];
          final currency = currencies?.lookup(product.currencyCode);
          final isCard =
              featureOn(Feature.vouchers) &&
              product.kind == ProductKind.service &&
              product.soldFromCodeStock;
          final have = stock?[product.id] ?? 0;
          final button = SizedBox(
            width: 132,
            child: FilledButton.tonal(
              onPressed: () => onTap(product),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                  if (currency != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      key: ValueKey('favorite-price-${product.id}'),
                      formatMinor(
                        book?.priceOf(product) ?? product.priceMinor,
                        decimals: currency.decimalPlaces,
                        locale: locale,
                        symbol: currency.symbol.isEmpty
                            ? currency.code
                            : currency.symbol,
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          );
          if (!isCard || stock == null) return button;
          // The stock of a card product, as a count in the corner of its
          // button: inside the button's own box, so the fixed-height bar
          // needs no extra line for it.
          final count = formatMinor(have, decimals: 0, locale: locale);
          return Stack(
            children: [
              button,
              PositionedDirectional(
                top: 2,
                end: 2,
                child: IgnorePointer(
                  child: Semantics(
                    label: l10n.stockCount(count),
                    excludeSemantics: true,
                    child: Container(
                      key: ValueKey('favorite-stock-${product.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: have == 0
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        count,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The secondary-total shortcut: one checkbox per currency, bound to the
/// invoice settings' "also show the total in" list.
class _SecondaryTotalsDialog extends ConsumerWidget {
  const _SecondaryTotalsDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final selected =
        ref.watch(extraTotalCurrenciesProvider).value ?? const <String>[];
    final sellable = ref.watch(sellableCurrenciesProvider);
    final all = ref.watch(currenciesProvider).value ?? const <Currency>[];

    String label(String code) {
      for (final currency in all) {
        if (currency.code == code) {
          return '${currency.code} · ${currency.nameFor(locale)}';
        }
      }
      return code;
    }

    // Every currency that can be converted, plus anything already chosen
    // that no longer can (disabled since) — so it can still be unticked.
    final codes = <String>[
      for (final currency in sellable) currency.code,
      for (final code in selected)
        if (!sellable.any((c) => c.code == code)) code,
    ];

    void toggle(String code, bool on) {
      ref
          .read(invoiceSettingsProvider.notifier)
          .change(
            (settings) => settings.copyWith(
              extraCurrencies: on
                  ? [
                      ...settings.extraCurrencies,
                      if (!settings.extraCurrencies.contains(code)) code,
                    ]
                  : [
                      for (final other in settings.extraCurrencies)
                        if (other != code) other,
                    ],
            ),
          );
    }

    return AlertDialog(
      title: Text(l10n.secondaryTotalTitle),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                l10n.extraCurrenciesHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
            for (final code in codes)
              CheckboxListTile(
                key: ValueKey('secondary-total-$code'),
                value: selected.contains(code),
                title: Text(label(code)),
                // A third currency cannot be added: two at most.
                onChanged: !selected.contains(code) && selected.length >= 2
                    ? null
                    : (on) => toggle(code, on ?? false),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.done),
        ),
      ],
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({
    this.compact = false,
    required this.onTap,
    required this.onPendingTap,
    required this.onAddNew,
  });

  /// A PHONE HELD SIDEWAYS WITH THE KEYBOARD UP (app 1.4.5): the results
  /// have some 80 dp between the search box and the keyboard. Their rows
  /// are then as low as a row can be, and "+ Add" lower still — so that
  /// the first product found is read whole under it, not guessed from the
  /// top of its name. (The same rows, only their height: nothing is rebuilt
  /// when the keyboard comes or goes.)
  ///
  /// THE NAME HAS THE WHOLE ROW (app 2.0.5): the two icons beside it took 80
  /// of the 300 dp on a small phone, and at a large system font a long name
  /// then ran to three or four lines, under the keyboard. Without them, and
  /// with its lines close together, it is two lines, and both are read.
  /// "+ Add" stays one line, however much was typed.
  final bool compact;

  final ValueChanged<Product> onTap;

  /// The row of a new item already in this sale was tapped.
  final ValueChanged<CartLine> onPendingTap;

  /// "+ Add «text»" was tapped: sell the typed text as a new item.
  final ValueChanged<String> onAddNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final results = ref.watch(saleSearchResultsProvider);
    final ctx = ref.watch(currencyContextProvider).value;
    final stock = ref.watch(voucherAvailabilityProvider).value;
    // WHOLESALE: the price a tap sells at (see the favorites bar).
    final book = ref.watch(saleListPricesProvider).value;
    final typed = ref
        .watch(saleSearchProvider)
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');

    return results.when(
      // Keep the previous results on screen while the next keystroke is being
      // searched, instead of flashing a spinner between letters.
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => LoadErrorView(error, stack),
      data: (found) {
        final products = found.products;
        // Offered whenever the typed text is not already a product. While the
        // results still belong to the previous keystroke the row is offered
        // too: the duplicate guard on save makes that harmless.
        final offerNew =
            typed.isNotEmpty && (found.query != typed || found.offersNewItem);
        // The typed name is a new item already in this sale: that line is
        // the match, and there is no "+ Add" for a second one.
        final pending = found.query == typed ? found.pendingMatch : null;
        final offset = (offerNew || pending != null) ? 1 : 0;
        return ListView.builder(
          itemCount: products.length + offset,
          itemBuilder: (context, index) {
            if (index < offset && pending != null) {
              final currency = ctx?.lookup(pending.priceCurrencyCode);
              return ListTile(
                key: const ValueKey('pending-item-match'),
                dense: compact ? true : null,
                visualDensity: compact ? VisualDensity.compact : null,
                leading: Icon(
                  Icons.shopping_cart_outlined,
                  color: theme.colorScheme.primary,
                ),
                title: Text(pending.name),
                subtitle: Text(
                  [
                    l10n.pendingItemInSale,
                    if (currency != null)
                      formatMinor(
                        pending.unitPriceMinor,
                        decimals: currency.decimalPlaces,
                        locale: locale,
                        symbol: currency.symbol.isEmpty
                            ? currency.code
                            : currency.symbol,
                      ),
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.add_circle_outline),
                onTap: () => onPendingTap(pending),
              );
            }
            if (index < offset) {
              return ListTile(
                key: const ValueKey('add-new-item'),
                dense: compact ? true : null,
                visualDensity: compact ? VisualDensity.compact : null,
                minTileHeight: compact ? 36 : null,
                minVerticalPadding: compact ? 2 : null,
                leading: Icon(
                  Icons.add_circle,
                  color: theme.colorScheme.primary,
                ),
                title: Text(
                  l10n.addNewItem(typed),
                  maxLines: compact ? 1 : null,
                  overflow: compact ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () => onAddNew(typed),
              );
            }
            final product = products[index - offset];
            final currency = ctx?.lookup(product.currencyCode);
            final isCard =
                featureOn(Feature.vouchers) &&
                product.kind == ProductKind.service &&
                product.soldFromCodeStock;
            final have = stock?[product.id] ?? 0;
            return ListTile(
              dense: compact ? true : null,
              visualDensity: compact ? VisualDensity.compact : null,
              minVerticalPadding: compact ? 0 : null,
              leading: compact
                  ? null
                  : Icon(
                      product.kind == ProductKind.goods
                          ? Icons.shopping_basket
                          : Icons.sim_card,
                    ),
              title: Text(
                product.name,
                style: compact
                    ? const TextStyle(fontSize: 14, height: 1.2)
                    : null,
                strutStyle: compact
                    ? const StrutStyle(
                        fontSize: 14,
                        height: 1.2,
                        forceStrutHeight: true,
                      )
                    : null,
              ),
              subtitle: currency == null
                  ? null
                  : Text(
                      key: ValueKey('search-row-detail-${product.id}'),
                      [
                        formatMinor(
                          book?.priceOf(product) ?? product.priceMinor,
                          decimals: currency.decimalPlaces,
                          locale: locale,
                          symbol: currency.symbol.isEmpty
                              ? currency.code
                              : currency.symbol,
                        ),
                        if (product.code != null) '#${product.code}',
                        if (isCard && stock != null)
                          have == 0
                              ? cardStockOutHint(l10n)
                              : l10n.stockCount(
                                  formatMinor(
                                    have,
                                    decimals: 0,
                                    locale: locale,
                                  ),
                                ),
                      ].join(' · '),
                    ),
              trailing: compact ? null : const Icon(Icons.add_circle_outline),
              onTap: () => onTap(product),
            );
          },
        );
      },
    );
  }
}

class _CartList extends ConsumerWidget {
  const _CartList({
    required this.totals,
    required this.onEdit,
    this.header,
    this.rowWidth,
  });

  final CartTotals? totals;
  final ValueChanged<CartLine> onEdit;

  /// A PHONE HELD SIDEWAYS: the favorites bar, as the first thing in the
  /// cart's own list — it scrolls away with the first lines, and the cart
  /// then has the whole height of its pane. Null upright (the bar is then a
  /// slot of the screen's column, as always).
  final Widget? header;

  /// The width a cart line has, where that is not the window's: the list
  /// pane of a phone held sideways.
  final double? rowWidth;

  /// [body] as it is — or, with a [header], under it in one list.
  Widget _underHeader(Widget body) {
    final header = this.header;
    if (header == null) return body;
    return ListView(
      children: [
        header,
        Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: body),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final totals = this.totals;
    final header = this.header;
    if (totals == null) {
      return _underHeader(const Center(child: CircularProgressIndicator()));
    }
    if (totals.isEmpty) {
      // Scrollable and min-size: with the keyboard up at a large system font
      // there is barely any room left here, and the empty-cart art overflowed
      // it by a pixel.
      return _underHeader(Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.shopping_cart_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(l10n.cartEmpty, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                l10n.cartEmptyHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ));
    }

    final currency = totals.currency;
    final symbol = currency.symbol.isEmpty ? currency.code : currency.symbol;
    final ctx = ref.watch(currencyContextProvider).value;
    final updatePrices =
        ref.watch(saleSettingsProvider).value?.updatePrices ?? true;
    final shortage = ref.watch(codeStockShortageProvider);
    // PROFIT (1.2.0): the lines priced below their cost, when the owner
    // asked to be told. A note on the line — never a question: Save stays
    // one tap. Not even read while the feature is off.
    final belowCost = featureOn(Feature.profit)
        ? ref.watch(belowCostLinesProvider).value ?? const <int>{}
        : const <int>{};
    // STOCK (2.0.0): the products of which more is sold than there is. A
    // note on the line and never a question; not even read while the shop
    // keeps no stock.
    final short = featureOn(Feature.inventory)
        ? ref.watch(cartStockProvider).value ?? const <int, StockShortage>{}
        : const <int, StockShortage>{};
    // The lines that come from another place than the sale (app 2.0.5).
    final places = featureOn(Feature.multiLocation) &&
            totals.lines.any((entry) => entry.line.locationId != null)
        ? ref.watch(stockPlacesProvider).value ?? const <StockLocation>[]
        : const <StockLocation>[];

    /// "Only 2 piece left" — or, with none there, what the stock becomes.
    String stockNote(StockShortage item) => item.haveThousandths > 0
        ? l10n.stkOnlyLeft(
            stockQty(item.haveThousandths, item.unitName, locale: locale),
          )
        : l10n.stkWillBe(
            stockQty(item.leftThousandths, item.unitName, locale: locale),
          );

    /// What saving the invoice will do to the catalog for this line, if
    /// anything: create the product, or remember the changed price. A card
    /// line the stock cannot cover says that instead.
    String? catalogHint(CartLine line) {
      if (shortage != null &&
          line.codeStock &&
          line.productId == shortage.productId) {
        return shortage.available == 0
            ? cardStockOutHint(l10n)
            : l10n.codeStockOnly(
                formatMinor(shortage.available, decimals: 0, locale: locale),
              );
      }
      if (line.createsProduct) return l10n.cartNewProduct;
      // WHOLESALE: a line whose price the seller typed says so — it is the
      // one a change of customer or level leaves alone — and so does a line
      // at the customer's special price.
      final mark = !featureOn(Feature.priceLevels)
          ? null
          : line.isManualPrice
          ? l10n.cartManualPrice
          : line.priceSource == PriceSource.special
          ? l10n.cartSpecialPrice
          : null;
      if (updatePrices && line.hasPriceOverride) {
        return mark == null
            ? l10n.cartPriceWillUpdate
            : '$mark · ${l10n.cartPriceWillUpdate}';
      }
      return mark;
    }

    /// "qty × unit price", the same wording as the printed invoice. A line
    /// priced in another currency shows its ORIGINAL price and currency
    /// ("10 × 5,000 SYP" next to a 3.85 USD total): the converted unit price
    /// is rounded on its own and would not multiply out to the line total.
    String detail(LineTotals entry) {
      final line = entry.line;
      final cross = line.priceCurrencyCode != currency.code;
      final origin = ctx?.lookup(line.priceCurrencyCode);
      final price = formatMinor(
        line.unitPriceMinor,
        decimals: origin?.decimalPlaces ?? entry.origDecimals,
        locale: locale,
        symbol: !cross
            ? symbol
            : (origin == null || origin.symbol.isEmpty
                  ? line.priceCurrencyCode
                  : origin.symbol),
      );
      final sold =
          '${formatQuantity(line.qtyThousandths, locale: locale)} × $price';
      // Sold by the package: what that is in base units ("= 24 قطعة").
      if (line.packageFactorThousandths == null) return sold;
      return [
        sold,
        '=',
        formatQuantity(line.baseQtyThousandths, locale: locale),
        ?line.baseUnitName,
      ].join(' ');
    }

    // Sideways the favorites bar is row 0 of this list, with no rule under
    // it; the lines follow.
    final first = header == null ? 0 : 1;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: totals.lines.length + first,
      separatorBuilder: (_, index) => index < first
          ? const SizedBox.shrink()
          : const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index < first) return header!;
        final entry = totals.lines[index - first];
        final line = entry.line;
        final hint = catalogHint(line);
        final total = formatMinor(
          entry.lineTotalMinor,
          decimals: currency.decimalPlaces,
          locale: locale,
          symbol: symbol,
        );
        final totalStyle = theme.textTheme.titleMedium;
        // The line total sits at the end of the row — while it takes at most
        // a third of it. A total in the hundreds of millions at a large
        // system font on a small phone is wider: it then goes on a line of
        // its own under the name, instead of leaving the name and the
        // "qty × price" line a column one letter wide.
        final totalFits = _fitsWidth(
          context,
          total,
          totalStyle,
          (rowWidth ?? MediaQuery.sizeOf(context).width) / 3,
        );
        final totalText = Text(
          total,
          key: ValueKey('cart-line-total-${line.id}'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: totalStyle,
        );
        return ListTile(
          onTap: () => onEdit(line),
          leading: Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              // Scaled down rather than wrapped: a long quantity ("12.345")
              // or unit name ("piece", a custom unit) must not push the box
              // past the height of the row.
              //
              // The quantity is Flexible: a list tile gives this box 56
              // pixels and no more, and at a large system font the two texts
              // at their own size are a pixel taller than that. The quantity
              // then scales down into what the unit leaves; at the ordinary
              // font both fit and nothing is scaled.
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      formatQuantity(line.qtyThousandths, locale: locale),
                      maxLines: 1,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                if (line.unitName != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        line.unitName!,
                        maxLines: 1,
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          title: Text(line.name),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(detail(entry), key: ValueKey('cart-line-detail-${line.id}')),
              if (hint != null)
                Text(
                  hint,
                  key: ValueKey('cart-line-hint-${line.id}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              if (belowCost.contains(line.id))
                Text(
                  l10n.costBelowWarning,
                  key: ValueKey('cart-line-below-cost-${line.id}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              if (places
                      .where((place) => place.id == line.locationId)
                      .firstOrNull
                  case final place?)
                Text(
                  l10n.locTakeFromPlace(placeName(l10n, place)),
                  key: ValueKey('cart-line-from-${line.id}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.tertiary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              if (short[line.id] case final item?)
                Text(
                  stockNote(item),
                  key: ValueKey('cart-line-stock-${line.id}'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: item.forbidden
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                ),
              if (!totalFits)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: theme.colorScheme.onSurface),
                    child: totalText,
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (totalFits) totalText,
              IconButton(
                tooltip: l10n.removeLine,
                icon: const Icon(Icons.delete_outline),
                onPressed: () =>
                    ref.read(cartProvider.notifier).remove(line.id),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// What became of the question "more than in stock?" ([short] is empty when
/// nothing had to be asked).
class _StockAnswer {
  const _StockAnswer({
    required this.allowed,
    this.short = const [],
    this.approvedByName,
  });

  final bool allowed;
  final List<StockShortage> short;

  /// The manager who let it through; null = whoever sold it may.
  final String? approvedByName;
}

/// One line of the audit log per product sold below its stock where the
/// shop forbids it. Never throws.
Future<void> _logBelowStock(
  ProviderContainer container,
  int? invoiceId,
  _StockAnswer answer,
) async {
  try {
    final audit = container.read(auditRepositoryProvider);
    final units = await container.read(unitsProvider.future);
    for (final item in answer.short) {
      final unit = units.where(
        (unit) => unit.nameAr == item.unitName || unit.nameEn == item.unitName,
      );
      await audit.log(
        AuditAction.stockBelowZero,
        productId: item.productId,
        productName: item.name,
        entityType: 'invoice',
        entityId: invoiceId,
        details: {
          'qty': item.leftThousandths,
          'unit': item.unitName,
          'unit_en': unit.firstOrNull?.nameFor('en'),
          'approved_by': answer.approvedByName,
        },
      );
    }
  } on Object catch (error, stack) {
    reportError(error, stack, context: 'stock audit');
  }
}

/// The totals panel while the keyboard is up: item count and total on one
/// line, nothing else. Save and the rest come back as soon as the keyboard
/// closes (the panel below is the same data, unshrunk).
class _CompactTotalBar extends StatelessWidget {
  const _CompactTotalBar({required this.totals, required this.locale});

  final CartTotals? totals;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final totals = this.totals;
    if (totals == null) return const SizedBox.shrink();
    final currency = totals.currency;

    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Text(
                totals.isEmpty
                    ? l10n.totalLabel
                    : l10n.itemsCount(totals.lines.length),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  formatMinor(
                    totals.totalMinor,
                    decimals: currency.decimalPlaces,
                    locale: locale,
                    symbol: currency.symbol.isEmpty
                        ? currency.code
                        : currency.symbol,
                  ),
                  key: const ValueKey('cart-total'),
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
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

/// Invoice currency, rate shortcut, discount, the big total and Save.
class _TotalsPanel extends ConsumerWidget {
  const _TotalsPanel({
    required this.totals,
    required this.cart,
    required this.locale,
    required this.sellable,
    required this.saving,
    required this.onCurrencyChanged,
    required this.onUpdateRate,
    required this.onDiscount,
    required this.onSave,
    required this.onCredit,
    required this.showCashReceived,
    required this.customer,
    required this.accountBlocker,
    required this.codeShortage,
    required this.onPickCustomer,
    required this.onRemoveCustomer,
    this.side = false,
  });

  /// A PHONE HELD SIDEWAYS: the panel is the pane beside the cart, as tall
  /// as the screen — see [_PanelLayout]. Upright (false) it is what it
  /// always was.
  final bool side;

  /// A card product in the cart asks for more codes than the stock holds.
  final CodeStockShortage? codeShortage;

  final CartTotals? totals;
  final Cart cart;
  final String locale;
  final List<Currency> sellable;
  final bool saving;
  final ValueChanged<String?> onCurrencyChanged;
  final VoidCallback onUpdateRate;
  final VoidCallback onDiscount;
  final VoidCallback onSave;

  /// Opens the payment sheet (partial payment / on credit). Null while the
  /// debt ledger is off: there is then no such button.
  final VoidCallback? onCredit;

  /// The "cash received" line (a setting, off by default).
  final bool showCashReceived;

  /// The customer attached to this sale, if any.
  final SaleCustomer? customer;

  /// The line that needs a customer account before the sale can be saved.
  final CartLine? accountBlocker;
  final VoidCallback onPickCustomer;
  final VoidCallback onRemoveCustomer;

  /// The currency whose rate the quick button talks about: the invoice
  /// currency when it is not the base one, otherwise the first non-base
  /// currency used in the cart, otherwise the first non-base currency.
  Currency? _rateFocus(CurrencyContext ctx, CartTotals totals) {
    if (totals.currency.code != ctx.baseCode) return totals.currency;
    for (final entry in totals.lines) {
      if (entry.line.priceCurrencyCode != ctx.baseCode) {
        return ctx.lookup(entry.line.priceCurrencyCode);
      }
    }
    for (final currency in sellable) {
      if (currency.code != ctx.baseCode) return currency;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ctx = ref.watch(currencyContextProvider).value;
    final totals = this.totals;
    if (totals == null || ctx == null) return const SizedBox.shrink();

    final currency = totals.currency;
    final symbol = currency.symbol.isEmpty ? currency.code : currency.symbol;
    String money(int minor) => formatMinor(
      minor,
      decimals: currency.decimalPlaces,
      locale: locale,
      symbol: symbol,
    );

    final focus = _rateFocus(ctx, totals);
    final needRate = totals.currenciesNeedingRate;
    // WHOLESALE: the levels this sale can be priced at. One level (or price
    // levels off) = no chip.
    final levels = featureOn(Feature.priceLevels)
        ? ref.watch(activePriceLevelsProvider).value ?? const <PriceLevel>[]
        : const <PriceLevel>[];

    return Material(
      elevation: 8,
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          // As tall as its lines, and no taller than the screen has left
          // (`_CartAndTotals`). The column itself — and the pane of a phone
          // held sideways — is put together by `_PanelLayout`.
          child: _PanelLayout(
            side: side,
              // Everything above the total. The total, the warnings and Save
              // always show; when the panel is held shorter than its lines,
              // these are the ones that scroll.
                  top: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // A Wrap, not a Row: at a large system font the rate shortcut
                      // is wider than what is left beside the currency picker, and it
                      // then takes a line of its own instead of overflowing.
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          // Optional on every sale, goods included.
                          if (featureOn(Feature.customers))
                            _CustomerChip(
                              customer: customer,
                              onTap: onPickCustomer,
                              onRemove: onRemoveCustomer,
                            ),
                          // "Take from" another place (app 2.0.2): for whoever
                          // may move stock, in a shop with several places.
                          if (featureOn(Feature.multiLocation))
                            const TakeFromChip(),
                          if (levels.length > 1)
                            _PriceLevelChip(
                              levels: levels,
                              selectedId: cart.priceLevelId,
                              locale: locale,
                            ),
                          if (sellable.length > 1)
                            DropdownButton<String>(
                              value:
                                  sellable.any((c) => c.code == currency.code)
                                  ? currency.code
                                  : null,
                              underline: const SizedBox.shrink(),
                              items: [
                                for (final option in sellable)
                                  DropdownMenuItem(
                                    value: option.code,
                                    child: Text(
                                      option.code == ctx.baseCode
                                          ? '${option.code} · ${l10n.baseBadge}'
                                          : option.code,
                                    ),
                                  ),
                              ],
                              onChanged: onCurrencyChanged,
                            )
                          else
                            Text(
                              '${l10n.invoiceCurrency}: ${currency.code}',
                              style: theme.textTheme.bodySmall,
                            ),
                          if (focus != null)
                            TextButton.icon(
                              onPressed: onUpdateRate,
                              icon: const Icon(
                                Icons.currency_exchange,
                                size: 18,
                              ),
                              label: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    rateLine(
                                      l10n,
                                      focus.code,
                                      formatRateValue(
                                        focus.rate,
                                        locale: locale,
                                      ),
                                      ctx.baseCode,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium,
                                  ),
                                  Text(
                                    focus.rateUpdatedAt == null
                                        ? l10n.rateNeverUpdated
                                        : shortDateFormat(locale)
                                              .add_jm()
                                              .format(
                                                focus.rateUpdatedAt!.toLocal(),
                                              ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: focus.rateUpdatedAt == null
                                          ? theme.colorScheme.error
                                          : theme.colorScheme.outline,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (totals.isNotEmpty) ...[
                        const Divider(height: 12),
                        Row(
                          children: [
                            Text(
                              l10n.itemsCount(totals.lines.length),
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(width: 8),
                            // The one flexible child: a subtotal in the millions at
                            // a large system font is wider than what is left of the
                            // row, and then it is cut short instead of overflowing.
                            Expanded(
                              child: totals.discountMinor == 0 &&
                                      totals.tax == null
                                  ? const SizedBox.shrink()
                                  : Text(
                                      [
                                        if (totals.discountMinor != 0)
                                          '${l10n.subtotalLabel}: '
                                              '${money(totals.subtotalMinor)}',
                                        // The tax inside (or on top of) the
                                        // total, while the tax display is on.
                                        if (totals.tax != null)
                                          '${l10n.taxNameDefault}: '
                                              '${money(totals.taxMinor)}',
                                      ].join(' · '),
                                      key: const ValueKey('cart-subtotal-tax'),
                                      textAlign: TextAlign.end,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall,
                                    ),
                            ),
                          ],
                        ),
                      ],
                      if (featureOn(Feature.discount) && totals.isNotEmpty)
                        Row(
                          children: [
                            // Flexible: at a large system font the discount button's
                            // own label is wider than the row.
                            Flexible(
                              child: TextButton.icon(
                                onPressed: onDiscount,
                                icon: const Icon(Icons.percent, size: 18),
                                label: Text(
                                  totals.discountMinor == 0
                                      ? l10n.discountTitle
                                      : '${l10n.discountLabel} − '
                                            '${money(totals.discountMinor)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            if (totals.discountMinor != 0)
                              IconButton(
                                tooltip: l10n.discountNone,
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => ref
                                    .read(cartProvider.notifier)
                                    .setDiscount(null),
                              ),
                          ],
                        ),
                    ],
                  ),
              total: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(l10n.totalLabel, style: theme.textTheme.titleMedium),
                  const SizedBox(width: 8),
                  // One flexible child, not a Spacer plus a Flexible: two
                  // flex children split the free space and the rounding of
                  // that division overflowed the row by a fraction of a pixel.
                  Expanded(
                    // (Sideways the pane is narrower than a phone is wide:
                    // a total too long for it is drawn smaller, never cut.)
                    child: _WholeAmount(
                      shrink: side,
                      child: Text(
                      money(totals.totalMinor),
                      key: const ValueKey('cart-total'),
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    ),
                  ),
                ],
              ),
              after: [
              for (final extra in totals.extraTotals)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    '≈ ${formatMinor(extra.totalMinor, decimals: extra.currency.decimalPlaces, locale: locale, symbol: extra.currency.symbol.isEmpty ? extra.currency.code : extra.currency.symbol)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.outline,
                    ),
                  ),
                ),
              // Optional: what the customer handed over, and the change.
              if (showCashReceived && totals.isNotEmpty)
                CashReceivedLine(totals: totals, locale: locale),
              if (needRate.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    l10n.rateNeeded(needRate.map((c) => c.code).join(', ')),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              // More cards than codes: the sale cannot be saved until the
              // quantity comes down or more codes are loaded.
              if (codeShortage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    codeShortage!.available == 0
                        ? cardStockOutText(l10n, codeShortage!.name)
                        : cardStockShortText(
                            l10n,
                            codeShortage!.name,
                            formatMinor(
                              codeShortage!.wanted,
                              decimals: 0,
                              locale: locale,
                            ),
                            formatMinor(
                              codeShortage!.available,
                              decimals: 0,
                              locale: locale,
                            ),
                          ),
                    key: const ValueKey('code-stock-short'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              // A product marked "requires customer account" is in the cart
              // and no account is attached. The sale cannot be saved, so
              // there is no Save to press: a line says why, and the button
              // in Save's place opens the picker. Once an account is
              // attached the button is Save again.
              //
              // One button, not a disabled Save plus a second one beside
              // the message: the panel has no height to spare on a small
              // phone, and a greyed-out Save does not say what to do next.
              if (accountBlocker != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    key: const ValueKey('account-required'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.badge_outlined,
                        size: 18,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.accountRequiredMessage(accountBlocker!.name),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              action: accountBlocker != null
                ? FilledButton.icon(
                  key: const ValueKey('choose-account'),
                  onPressed: onPickCustomer,
                  icon: const Icon(Icons.person_search),
                  label: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Text(
                      l10n.chooseAccount,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ),
                )
              :
                // SAVE saves the sale as paid in full, at once: one tap, as
                // it always was. The button beside it is for the sale that
                // is not paid in full — it opens the payment sheet.
                //
                // Three parts to two when the ledger is on; the label of the
                // second one scales down rather than wrap, so both buttons
                // stay one line high on a small phone at a large font.
                // IntrinsicHeight: both buttons as tall as the taller one.
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 3,
                        child: FilledButton.icon(
                          key: const ValueKey('sale-save'),
                          onPressed:
                              cart.isEmpty ||
                                  saving ||
                                  needRate.isNotEmpty ||
                                  codeShortage != null
                              ? null
                              : onSave,
                          icon: saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check),
                          label: Padding(
                            padding: const EdgeInsets.all(10),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                l10n.save,
                                maxLines: 1,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (onCredit != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton(
                            key: const ValueKey('sale-credit'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed:
                                cart.isEmpty ||
                                    saving ||
                                    needRate.isNotEmpty ||
                                    codeShortage != null
                                ? null
                                : onCredit,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(l10n.saleCreditButton, maxLines: 1),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

/// The lines of the totals panel, put together.
///
/// UPRIGHT (not [side]) it is the column the panel always was: as tall as
/// its lines; held shorter than them (`_CartAndTotals`), the lines above the
/// total ([top]) scroll, and the total, what is said under it ([after]: the
/// total in other currencies, the cash received, the warnings) and Save
/// ([action]) never leave the screen.
///
/// A PHONE HELD SIDEWAYS ([side]): the panel is the pane beside the cart
/// and has the whole height of the screen — which is 280 dp, not enough to
/// promise every line a place. So ONE thing is pinned, at the foot: Save.
/// Everything else is one list above it, in the order it always had, and
/// that list starts at its END: the total, with its warnings, is what shows
/// first, right over Save — the customer, the price level and the discount
/// are above it, on screen while they fit (they do on most phones) and one
/// stroke up when they do not. With room to spare the lines above the total
/// sit at the top of the pane and the total at its foot.
class _PanelLayout extends StatelessWidget {
  const _PanelLayout({
    required this.side,
    required this.top,
    required this.total,
    required this.after,
    required this.action,
  });

  final bool side;

  /// The lines above the total: customer, price level, currency, the rate
  /// shortcut, the item count and the discount.
  final Widget top;

  /// The total.
  final Widget total;

  /// What is said under the total.
  final List<Widget> after;

  /// Save (with "Credit / Partial" beside it), or "Choose account".
  final Widget action;

  @override
  Widget build(BuildContext context) {
    if (!side) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('sale-panel-top'),
              child: top,
            ),
          ),
          total,
          ...after,
          const SizedBox(height: 8),
          action,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, view) => SingleChildScrollView(
              key: const ValueKey('sale-panel-top'),
              reverse: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: view.maxHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    top,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [total, ...after],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        action,
      ],
    );
  }
}

/// An amount on one line. Where [shrink] is set, one too long for its place
/// is drawn smaller instead of being cut short with "…": a total must be
/// read whole.
class _WholeAmount extends StatelessWidget {
  const _WholeAmount({required this.shrink, required this.child});

  final bool shrink;
  final Widget child;

  @override
  Widget build(BuildContext context) => shrink
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerEnd,
          child: child,
        )
      : child;
}

/// WHOLESALE: the price level of this sale, beside the customer chip. Tap to
/// choose another: the sale moves to it and every line the seller did not
/// price by hand is priced again (see `repriceSale`). Attaching a customer
/// moves it too, to that customer's level.
class _PriceLevelChip extends StatelessWidget {
  const _PriceLevelChip({
    required this.levels,
    required this.selectedId,
    required this.locale,
  });

  /// The active levels, Retail first.
  final List<PriceLevel> levels;

  /// Null = Retail.
  final int? selectedId;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final current = levels.firstWhere(
      (level) => level.id == (selectedId ?? retailLevelId),
      orElse: () => levels.first,
    );
    return PopupMenuButton<int>(
      key: const ValueKey('sale-level-chip'),
      tooltip: l10n.salePriceLevel,
      initialValue: current.id,
      onSelected: (id) async {
        final container = ProviderScope.containerOf(context, listen: false);
        // Another level is every price of the sale changed (1.3.0).
        if (id != current.id &&
            !await authorize(context, Permission.changePrice)) {
          return;
        }
        repriceSale(container, levelId: id == retailLevelId ? null : id);
      },
      itemBuilder: (context) => [
        for (final level in levels)
          PopupMenuItem<int>(
            key: ValueKey('sale-level-${level.id}'),
            value: level.id,
            child: Text(level.nameFor(locale)),
          ),
      ],
      child: Chip(
        avatar: Icon(
          Icons.sell_outlined,
          size: 18,
          // Not Retail: the sale is priced differently, and that shows.
          color: current.isRetail ? null : theme.colorScheme.primary,
        ),
        // Bounded, like the customer's name beside it.
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            current.nameFor(locale),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

/// The "Customer" chip in the totals area. Empty: tap to attach a customer
/// to this sale. Filled: the customer's name (and card number), tap to
/// change, × to remove.
class _CustomerChip extends StatelessWidget {
  const _CustomerChip({
    required this.customer,
    required this.onTap,
    required this.onRemove,
  });

  final SaleCustomer? customer;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final customer = this.customer;
    if (customer == null) {
      return ActionChip(
        key: const ValueKey('sale-customer-chip'),
        avatar: const Icon(Icons.person_add_alt, size: 18),
        label: Text(l10n.saleCustomerChip),
        onPressed: onTap,
      );
    }
    final label = [
      customer.name,
      if (featureOn(Feature.accounts) && customer.accountNumber != null)
        ltrIsolate(customer.accountNumber!),
    ].join(' · ');
    return InputChip(
      key: const ValueKey('sale-customer-chip'),
      avatar: const Icon(Icons.person, size: 18),
      // Bounded: a long name must not push the currency picker and the rate
      // shortcut off the row.
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      onPressed: onTap,
      onDeleted: onRemove,
      deleteButtonTooltipMessage: l10n.saleCustomerRemove,
    );
  }
}
