import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/fit_one_line.dart';
import '../../core/widgets/hardware_keys.dart';
import '../../core/widgets/number_pad.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/unit.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../stock/location_screens.dart' show LineTakeFromChip;
import '../users/authorize.dart';
import '../vouchers/voucher_providers.dart';
import 'sale_providers.dart';

/// Opens the quantity / unit-price sheet for [line] and returns the edited
/// line, or null when the user cancels.
///
/// [startAtPrice] is the "type-to-sell" entry: the price field is empty and
/// selected, so the seller types the price straight away.
Future<CartLine?> showQuantitySheet(
  BuildContext context, {
  required CartLine line,
  bool isEdit = false,
  bool startAtPrice = false,
  bool priceUnlocked = false,
  SheetPricing? pricing,
  ValueChanged<String>? onScan,
}) {
  return showModalBottomSheet<CartLine>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => QuantitySheet(
      line: line,
      isEdit: isEdit,
      startAtPrice: startAtPrice,
      priceUnlocked: priceUnlocked,
      pricing: pricing,
      onScan: onScan,
    ),
  );
}

/// WHOLESALE: what the sheet needs to price a saved product's line by the
/// catalog — its prices and packages, the level table, the sale's level and
/// the product's own (base) unit. Null while price levels and packages are
/// both off: the sheet is then exactly the sheet it always was.
class SheetPricing {
  const SheetPricing({
    required this.pricing,
    required this.levels,
    required this.levelId,
    this.baseUnitName,
    this.unitNames = const {},
  });

  final ProductPricing pricing;
  final Map<int, PriceLevel> levels;

  /// The sale's price level (null = Retail).
  final int? levelId;

  /// The product's own unit, and its name in the app language.
  int? get baseUnitId => pricing.baseUnitId;
  final String? baseUnitName;

  /// The name of each package's unit, in the app language.
  final Map<int, String> unitNames;

  ResolvedPrice priceOf(int? packageId) => resolvePrice(
    pricing: pricing,
    levels: levels,
    levelId: levelId,
    packageId: packageId,
  );
}

/// Which of the two big fields the keypad is typing into.
enum _Field { qty, price }

/// The order the unit chips are offered in: the unit used for the last new
/// item first (the one this shop keeps reaching for), then the unit this line
/// already has, then the rest in their own order. Each unit appears once.
///
/// Pure, so the order is unit-tested without the sheet.
List<Unit> orderUnitsForPicker(
  List<Unit> units, {
  int? lastUsedId,
  int? lineUnitId,
}) {
  final taken = <int>{};
  final ordered = <Unit>[];
  void first(int? id) {
    if (id == null) return;
    for (final unit in units) {
      if (unit.id == id && taken.add(id)) ordered.add(unit);
    }
  }

  first(lastUsedId);
  first(lineUnitId);
  for (final unit in units) {
    if (unit.id != null && taken.add(unit.id!)) ordered.add(unit);
  }
  return ordered;
}

/// Fast quantity + price entry: a numeric keypad (no OS keyboard), quick
/// quantity buttons, a row of unit chips, an editable unit price and the line
/// total updating live.
///
/// The unit chips are there for every GOODS line, saved product or not: the
/// unit is what a seller re-picks most often (the same sugar sold by the kilo
/// and by the bag), so it must not hide behind "more". Changing it on a saved
/// product's line changes THAT LINE only — the product keeps its own unit; on
/// an item typed into the sale it is the unit the new product gets.
///
/// For an item typed into the sale (a line with no product id) the same sheet
/// also carries a "don't save as a product" checkbox and a "more" link that
/// unfolds type / currency, so a new product is described without leaving the
/// sale.
class QuantitySheet extends ConsumerStatefulWidget {
  const QuantitySheet({
    super.key,
    required this.line,
    required this.isEdit,
    this.startAtPrice = false,
    this.priceUnlocked = false,
    this.pricing,
    this.onScan,
  });

  final CartLine line;
  final bool isEdit;
  final bool startAtPrice;

  /// PERMISSIONS (app 1.3.0): whoever opened the sheet already has the go
  /// for "change price at sale" (a new item's price is typed, and that was
  /// checked before the sheet opened). Otherwise the price is the catalog's
  /// until the seller taps it — and a seller whose role may not change
  /// prices then asks a manager, once for this sheet ([_unlockPrice]).
  final bool priceUnlocked;

  /// See [SheetPricing]; null = no wholesale pricing for this line.
  final SheetPricing? pricing;

  /// A scanner in keyboard mode typed this code while the sheet was open
  /// (app 2.0.5): the line is taken as it stands — as Add would — and whoever
  /// opened the sheet sells the code next. A line that cannot be added yet
  /// (no price) stays open, its numbers untouched.
  final ValueChanged<String>? onScan;

  @override
  ConsumerState<QuantitySheet> createState() => _QuantitySheetState();
}

class _QuantitySheetState extends ConsumerState<QuantitySheet> {
  late String _qtyText = quantityToPlainText(widget.line.qtyThousandths);
  late String _priceText = '';
  late String _priceCurrencyCode = widget.line.priceCurrencyCode;
  late _Field _active = widget.startAtPrice ? _Field.price : _Field.qty;

  /// With [QuantitySheet.startAtPrice] the price stays empty instead of being
  /// prefilled from the line.
  late bool _priceInitialized = widget.startAtPrice;

  /// The unit of THIS line, picked from the chips.
  late int? _unitId = widget.line.unitId;
  late String? _unitName = widget.line.unitName;

  // Only used for an item typed into the sale.
  late ProductKind _kind = widget.line.kind;
  late bool _dontSave = !widget.line.saveAsProduct;
  bool _showMore = false;

  // ---- Wholesale ---------------------------------------------------------

  /// The package this line is sold by (null = the base unit).
  late int? _packageId = widget.line.packageId;
  late int? _packageFactor = widget.line.packageFactorThousandths;

  /// A new item sold at a level above Retail: "also set as Retail".
  late bool _alsoRetail = widget.line.alsoSetRetail;

  /// The catalog prices of this line's product, when wholesale pricing is
  /// on and the line is a saved product.
  SheetPricing? get _catalog =>
      widget.line.productId == null ? null : widget.pricing;

  /// The unit chips are the product's own packages (and its base unit)
  /// instead of every unit of the shop.
  bool get _hasPackages =>
      featureOn(Feature.packages) &&
      _effectiveKind == ProductKind.goods &&
      (_catalog?.pricing.packages.isNotEmpty ?? false);

  /// Sells by [package] (null = the base unit): the unit, the factor and —
  /// because a carton does not cost what a piece costs — the price, which
  /// becomes that unit's catalog price again.
  void _selectPackage(ProductPackage? package, int decimals) {
    final catalog = _catalog!;
    setState(() {
      _packageId = package?.id;
      _packageFactor = package?.factorThousandths;
      _unitId = package?.unitId ?? catalog.baseUnitId;
      _unitName = package == null
          ? catalog.baseUnitName
          : catalog.unitNames[package.unitId];
      _priceCurrencyCode = catalog.pricing.currencyCode;
      _priceText = minorToPlainText(
        catalog.priceOf(package?.id).priceMinor,
        decimals: decimals,
      );
      _pristine[_Field.price] = true;
    });
  }

  /// The edited line. With catalog pricing it also says where its price
  /// came from: the level's (or the customer's special) price when the
  /// seller left it alone, MANUAL when a different one was typed.
  CartLine _result({
    required int qty,
    required int priceMinor,
    required String currencyCode,
    required ProductKind kind,
    required String? unitName,
    required bool levelAboveRetail,
  }) {
    final catalog = _catalog;
    final line = widget.line.copyWith(
      qtyThousandths: qty,
      unitPriceMinor: priceMinor,
      priceCurrencyCode: currencyCode,
      kind: kind,
      // Also for a saved product: the unit travels with THIS line (and
      // with its invoice item), never back into the catalog.
      unitId: () => kind == ProductKind.goods ? _unitId : null,
      unitName: () => unitName,
      saveAsProduct: _isTypedItem ? !_dontSave : null,
      packageId: () => _packageId,
      packageFactorThousandths: () => _packageFactor,
      baseUnitName: () => _packageId == null ? null : catalog?.baseUnitName,
      alsoSetRetail: _isTypedItem
          ? _alsoRetail && levelAboveRetail && !_dontSave
          : null,
      locationId: () => _locationId,
    );
    if (catalog == null) return line;
    final list = catalog.priceOf(_packageId);
    return line.withListPrice(
      list,
      currencyCode: catalog.pricing.currencyCode,
      unitId: _packageId == null ? widget.line.listUnitId : _unitId,
      keepPrice:
          priceMinor != list.priceMinor ||
          currencyCode != catalog.pricing.currencyCode,
    );
  }

  /// An item typed into the sale, not a saved product (yet).
  bool get _isTypedItem => widget.line.productId == null;

  /// The kind in force: only a typed item can change it.
  ProductKind get _effectiveKind => _isTypedItem ? _kind : widget.line.kind;

  /// The unit shown next to the quantity: services have none.
  String? get _shownUnit =>
      _effectiveKind == ProductKind.goods ? _unitName : null;

  /// A field still showing its prefilled value: the first digit typed
  /// replaces it instead of appending, the way a cashier expects (opening a
  /// line that says 1 and typing 3 means 3, not 13).
  ///
  /// A field becomes pristine again every time it is tapped — tapping it is
  /// the seller restating that number — and its value is then drawn
  /// highlighted, so it is visible that the next key replaces it.
  final _pristine = {_Field.qty: true, _Field.price: true};

  /// Whether the price may be changed in this sheet: said by the caller, or
  /// found out the first time the seller reaches for it.
  late bool _priceOpen = widget.priceUnlocked;
  bool _asking = false;

  /// The place this line takes its goods from; null = the sale's.
  late int? _locationId = widget.line.locationId;

  /// What the main button does now; null while it is greyed.
  VoidCallback? _addLine;

  /// "Change price at sale": true at once for a user who may (and in a shop
  /// without users — nothing is asked, nothing is shown); otherwise the
  /// manager's PIN, once, and the price is open until the sheet closes.
  ///
  /// [change] runs AT ONCE, in the tap itself, for whoever may — exactly as
  /// before permissions existed; only someone who has to ask waits for the
  /// answer.
  void _withPrice(VoidCallback change) {
    if (_priceOpen ||
        _active == _Field.price ||
        userMay(context, Permission.changePrice)) {
      _priceOpen = true;
      change();
      return;
    }
    _unlockPrice().then((ok) {
      if (ok && mounted) change();
    });
  }

  Future<bool> _unlockPrice() async {
    if (_priceOpen) return true;
    if (_asking) return false;
    _asking = true;
    try {
      final ok = await authorize(context, Permission.changePrice);
      if (!mounted) return false;
      if (ok) _priceOpen = true;
      return ok;
    } finally {
      _asking = false;
    }
  }

  /// The keypad types into [field] from now on, with its value selected: the
  /// next key replaces it.
  void _focusField(_Field field) {
    setState(() {
      _active = field;
      _pristine[field] = true;
    });
  }

  static const _maxQtyDecimals = 3;
  static const _maxDigits = 12;

  int get _priceDecimals =>
      ref
          .read(currencyContextProvider)
          .value
          ?.lookup(_priceCurrencyCode)
          ?.decimalPlaces ??
      0;

  void _initPrice(int decimals) {
    if (_priceInitialized) return;
    _priceInitialized = true;
    _priceText = minorToPlainText(
      widget.line.unitPriceMinor,
      decimals: decimals,
    );
  }

  String get _buffer => _active == _Field.qty ? _qtyText : _priceText;

  void _setBuffer(String value) {
    setState(() {
      _pristine[_active] = false;
      if (_active == _Field.qty) {
        _qtyText = value;
      } else {
        _priceText = value;
      }
    });
  }

  /// A card sold from code stock is sold in whole cards.
  int get _maxDecimals => _active == _Field.qty
      ? (widget.line.codeStock ? 0 : _maxQtyDecimals)
      : _priceDecimals;

  void _tapDigit(String digit) {
    var text = _pristine[_active]! ? '' : _buffer;
    if (text.contains('.')) {
      final decimals = text.length - text.indexOf('.') - 1;
      if (decimals >= _maxDecimals) return;
    } else if (text == '0') {
      text = '';
    }
    if (text.replaceAll('.', '').length >= _maxDigits) return;
    _setBuffer('$text$digit');
  }

  void _tapSeparator() {
    if (_maxDecimals == 0) return;
    final text = _pristine[_active]! ? '' : _buffer;
    if (text.contains('.')) return;
    _setBuffer(text.isEmpty ? '0.' : '$text.');
  }

  void _backspace() {
    // Backspace on a value that is still selected clears it outright instead
    // of nibbling a digit off a number the seller is replacing anyway;
    // typing then starts from empty.
    if (_pristine[_active]!) {
      _setBuffer('');
      return;
    }
    final text = _buffer;
    _setBuffer(text.isEmpty ? '' : text.substring(0, text.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final ctxAsync = ref.watch(currencyContextProvider);
    final ctx = ctxAsync.value;
    if (ctx == null) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final priceCurrency = ctx.lookup(_priceCurrencyCode) ?? ctx.base;
    _priceCurrencyCode = priceCurrency.code;
    _initPrice(priceCurrency.decimalPlaces);

    final invoiceCode = ref.watch(cartProvider).effectiveCurrencyCode(ctx);
    final invoiceCurrency = ctx.require(invoiceCode);

    final qty = parsePlainQuantityThousandths(_qtyText);
    final priceMinor = parsePlainAmountMinor(
      _priceText,
      decimals: priceCurrency.decimalPlaces,
    );
    // A product sold from code stock: whole cards, and never more than the
    // stock holds. What the other lines of the cart already take counts —
    // the same card at two prices is two lines drawing on one stock.
    final cardId = widget.line.codeStock ? widget.line.productId : null;
    int? cardsLeft;
    if (cardId != null) {
      final stock = ref.watch(voucherAvailabilityProvider).value;
      if (stock != null) {
        var taken = 0;
        for (final other in ref.watch(cartProvider).lines) {
          if (!other.codeStock || other.productId != cardId) continue;
          if (widget.isEdit && other.id == widget.line.id) continue;
          taken += (other.qtyThousandths + 999) ~/ 1000;
        }
        cardsLeft = (stock[cardId] ?? 0) - taken;
        if (cardsLeft < 0) cardsLeft = 0;
      }
    }
    final wholeCards = cardId == null || (qty != null && qty % 1000 == 0);
    final overStock =
        cardsLeft != null && qty != null && qty > cardsLeft * 1000;
    final valid =
        qty != null &&
        qty > 0 &&
        priceMinor != null &&
        wholeCards &&
        !overStock;
    final kind = _effectiveKind;
    final unitName = _shownUnit;
    // A price changed by someone who may not change product prices is
    // this sale's price only: the catalog keeps its own. (A permission of
    // its own since 1.4.5. A client of a shop too, since 1.4.1: by the same
    // permission.)
    final updatesProductPrice =
        (ref.watch(saleSettingsProvider).value?.updatePrices ?? true) &&
        userMay(context, Permission.editPrices);

    final draft = widget.line.copyWith(
      qtyThousandths: qty != null && qty > 0 ? qty : 1,
      unitPriceMinor: priceMinor ?? 0,
      priceCurrencyCode: priceCurrency.code,
    );
    final preview = computeCartTotals(
      Cart(invoiceCurrencyCode: ref.watch(cartProvider).invoiceCurrencyCode)
          .add(draft),
      ctx,
    );
    final lineTotal = valid ? preview.lines.first.lineTotalMinor : 0;

    // A new item at a level above Retail is priced AT that level.
    final saleLevelId = featureOn(Feature.priceLevels)
        ? ref.watch(cartProvider).priceLevelId
        : null;
    final saleLevel = saleLevelId == null
        ? null
        : ref.watch(priceLevelsProvider).value?[saleLevelId];
    final levelAboveRetail = saleLevel != null && !saleLevel.isRetail;
    final allLevels = levelAboveRetail
        ? ref.watch(priceLevelsProvider).value ?? const <int, PriceLevel>{}
        : const <int, PriceLevel>{};
    final retailName = allLevels[retailLevelId]?.nameFor(locale);

    final sellable = ref.watch(sellableCurrenciesProvider);
    // Every GOODS line gets the chips, so the unit table is always needed.
    final units = kind == ProductKind.goods
        ? orderUnitsForPicker(
            ref.watch(unitsProvider).value ?? const <Unit>[],
            lastUsedId: ref.watch(newItemUnitProvider).value?.id,
            lineUnitId: widget.line.unitId,
          )
        : const <Unit>[];

    // Cancel / Add stay pinned at the foot of the sheet while everything
    // above them scrolls: on a small phone at a large system font the keypad
    // alone is taller than what is left of the screen, and the seller must
    // never have to scroll to reach the button that adds the line.
    //
    // On an ordinary phone nothing scrolls: the keypad's keys get shorter
    // (down to 44 dp) until the whole keypad fits above the buttons. A
    // Samsung 1080×2340 at the default font hid the ".", "0" and backspace
    // row under them. Only when even the smallest keys do not fit — a very
    // small screen, a very large font — does the sheet scroll.
    const scrollPadding = EdgeInsets.fromLTRB(16, 12, 16, 8);
    // A PHONE HELD SIDEWAYS (app 1.4.5): under the pinned buttons there are
    // some 250 dp — the form OR the keypad, never both, and a seller who
    // has to scroll to the digits for every item does not sell. There the
    // keypad stands BESIDE the form (see [_SidewaysSheet]): both are on the
    // screen at once and only the form scrolls.
    final sideways = isSidewaysPhone(context);
    NumberPad keypadOf(double padHeight) {
      final (keyHeight, gap) = NumberPad.sizeFor(padHeight);
      return NumberPad(
        locale: locale,
        separatorEnabled: _maxDecimals > 0,
        keyHeight: keyHeight,
        keyGap: gap,
        onDigit: _tapDigit,
        onSeparator: _tapSeparator,
        onBackspace: _backspace,
        onClear: () => _setBuffer(''),
      );
    }

    void add() => Navigator.of(context).pop(
      _result(
        qty: qty!,
        priceMinor: priceMinor!,
        currencyCode: priceCurrency.code,
        kind: kind,
        unitName: unitName,
        levelAboveRetail: levelAboveRetail,
      ),
    );

    _addLine = valid ? add : null;

    return HardwareKeypad(
      onDigit: _tapDigit,
      onSeparator: _tapSeparator,
      onBackspace: _backspace,
      onClear: () => _setBuffer(''),
      onEnter: _addLine,
      remember: _remember,
      onScan: widget.onScan == null ? null : _scanned,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) => _SidewaysSheet(
                sideways: sideways,
                maxHeight: constraints.maxHeight,
                padding: scrollPadding,
                keypad: keypadOf,
                upright: (form) => SingleChildScrollView(
                  key: const ValueKey('qty-sheet-scroll'),
                  padding: scrollPadding,
                  child: KeypadFit(
                    availableHeight:
                        constraints.maxHeight - scrollPadding.vertical,
                    minKeypadHeight: _keypadGap + NumberPad.minHeight,
                    maxKeypadHeight: _keypadGap + NumberPad.height,
                    keypad: LayoutBuilder(
                      builder: (context, pad) => Padding(
                        padding: const EdgeInsets.only(top: _keypadGap),
                        child: keypadOf(pad.maxHeight - _keypadGap),
                      ),
                    ),
                    top: form,
                  ),
                ),
                form: _form(
                  l10n: l10n,
                  theme: theme,
                  locale: locale,
                  ctx: ctx,
                  priceCurrency: priceCurrency,
                  invoiceCurrency: invoiceCurrency,
                  sellable: sellable,
                  units: units,
                  kind: kind,
                  unitName: unitName,
                  qty: qty,
                  priceMinor: priceMinor,
                  lineTotal: lineTotal,
                  updatesProductPrice: updatesProductPrice,
                  cardsLeft: cardsLeft,
                  overStock: overStock,
                  alsoRetailLabel: levelAboveRetail && retailName != null
                      ? l10n.newItemAlsoRetail(
                          saleLevel.nameFor(locale),
                          retailName,
                        )
                      : null,
                ),
              ),
            ),
          ),
          Padding(
            // The keyboard's inset sits under the buttons, so the footer stays
            // just above an OS keyboard raised over the sheet.
            //
            // The sheet reaches the bottom edge of the screen (the bottom
            // sheet applies no safe area there), and on an edge-to-edge phone
            // the navigation bar is drawn over that edge: the buttons sit
            // above it too.
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              12 +
                  math.max(
                    MediaQuery.viewInsetsOf(context).bottom,
                    MediaQuery.viewPaddingOf(context).bottom,
                  ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(l10n.cancel),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: valid ? add : null,
                    child: Text(widget.isEdit ? l10n.updateLine : l10n.addToCart),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What is typed in the two fields, to be put back after a scan.
  VoidCallback _remember() {
    final (qty, price) = (_qtyText, _priceText);
    final pristine = {..._pristine};
    return () => setState(() {
      _qtyText = qty;
      _priceText = price;
      _pristine.addAll(pristine);
    });
  }

  /// (The numbers are back in the next frame, and with them what Add would
  /// add.)
  void _scanned(String code) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _addLine == null) return;
      widget.onScan!(code);
      _addLine!();
    });
  }

  /// The scrolling part: name, unit chips, the two big fields, the "more"
  /// block, the live line total, the quantity presets and the keypad.
  Widget _form({
    required AppLocalizations l10n,
    required ThemeData theme,
    required String locale,
    required CurrencyContext ctx,
    required Currency priceCurrency,
    required Currency invoiceCurrency,
    required List<Currency> sellable,
    required List<Unit> units,
    required ProductKind kind,
    required String? unitName,
    required int? qty,
    required int? priceMinor,
    required int lineTotal,
    required bool updatesProductPrice,
    required int? cardsLeft,
    required bool overStock,
    required String? alsoRetailLabel,
  }) {
    final lineTotalStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.bold,
    );
    // Making a product of a new item is "add products" (1.4.5).
    final mayManageProducts = userMay(context, Permission.addProducts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 44,
            height: 4,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: theme.dividerColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Text(
          widget.line.name,
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        if (widget.line.code != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '#${widget.line.code}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        // Several places (app 2.0.5): where this one line comes from. Goods
        // only — a service leaves no shelf.
        if (featureOn(Feature.multiLocation) &&
            !_isTypedItem &&
            widget.line.kind == ProductKind.goods)
          LineTakeFromChip(
            chosen: _locationId,
            onChosen: (id) => setState(() => _locationId = id),
          ),
        // A card sold from code stock: how many there are to sell — and, in
        // the error colour, that the quantity asks for more than that.
        if (cardsLeft != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              cardsLeft == 0
                  ? cardStockOutHint(l10n)
                  : overStock
                  ? l10n.codeStockOnly(
                      formatMinor(cardsLeft, decimals: 0, locale: locale),
                    )
                  : l10n.stockCount(
                      formatMinor(cardsLeft, decimals: 0, locale: locale),
                    ),
              key: const ValueKey('qty-stock'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: cardsLeft == 0 || overStock
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ),
        // The unit, right under the name and one tap away. A service or a
        // top-up card has no unit at all, so the row is not shown for it.
        //
        // WHOLESALE: a product that has packages is sold by ITS units — the
        // base unit and each package — and picking one prices the line.
        if (_hasPackages) ...[
          const SizedBox(height: 10),
          _PackageChips(
            catalog: _catalog!,
            selectedPackageId: _packageId,
            locale: locale,
            noneLabel: l10n.unitNone,
            onChanged: (package) =>
                _selectPackage(package, priceCurrency.decimalPlaces),
          ),
          // "2 كرتونة = 24 قطعة": what the quantity is in base units.
          if (_packageFactor != null && qty != null && qty > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                [
                  formatQuantity(qty, locale: locale),
                  ?unitName,
                  '=',
                  formatQuantity(
                    baseQuantityThousandths(qty, _packageFactor!),
                    locale: locale,
                  ),
                  ?_catalog?.baseUnitName,
                ].join(' '),
                key: const ValueKey('package-equals'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
        ] else if (kind == ProductKind.goods && units.isNotEmpty) ...[
          const SizedBox(height: 10),
          _UnitChips(
            units: units,
            selectedId: _unitId,
            locale: locale,
            noneLabel: l10n.unitNone,
            onChanged: (unit) => setState(() {
              _unitId = unit?.id;
              _unitName = unit?.nameFor(locale);
            }),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ValueField(
                fieldKey: 'qty',
                label: l10n.quantityLabel,
                value: _qtyText.isEmpty
                    ? '0'
                    : formatTypedNumber(_qtyText, locale),
                suffix: unitName,
                selected: _active == _Field.qty,
                // Nothing typed into it yet, so its value is shown
                // selected: the next key replaces it.
                valueSelected: _pristine[_Field.qty]! && _qtyText.isNotEmpty,
                invalid: qty == null || qty <= 0,
                onTap: () => _focusField(_Field.qty),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ValueField(
                fieldKey: 'price',
                label: l10n.unitPriceLabel,
                value: _priceText.isEmpty
                    ? '0'
                    : formatTypedNumber(_priceText, locale),
                suffix: priceCurrency.symbol.isEmpty
                    ? priceCurrency.code
                    : priceCurrency.symbol,
                selected: _active == _Field.price,
                valueSelected:
                    _pristine[_Field.price]! && _priceText.isNotEmpty,
                // An empty price is not wrong, just not typed yet: no red
                // border, but "Add" stays disabled.
                muted: _priceText.isEmpty,
                invalid: priceMinor == null && _priceText.isNotEmpty,
                onTap: () => _withPrice(() => _focusField(_Field.price)),
              ),
            ),
          ],
        ),
        if (_isTypedItem) ...[
          Row(
            children: [
              // Started from a barcode: becoming a product that carries it
              // is the whole point, so "don't save" is not offered.
              if (widget.line.barcode != null)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 12),
                    child: Text(
                      l10n.newItemSavedWithBarcode,
                      key: const ValueKey('new-item-barcode-saved'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: InkWell(
                    key: const ValueKey('new-item-dont-save'),
                    // Making a product of it is "add products".
                    onTap: mayManageProducts
                        ? () => setState(() => _dontSave = !_dontSave)
                        : null,
                    child: Row(
                      children: [
                        Checkbox(
                          value: _dontSave,
                          onChanged: mayManageProducts
                              ? (value) =>
                                  setState(() => _dontSave = value ?? false)
                              : null,
                        ),
                        Flexible(
                          child: Text(
                            l10n.newItemDontSave,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              TextButton(
                key: const ValueKey('new-item-more'),
                onPressed: () => setState(() => _showMore = !_showMore),
                child: Text(_showMore ? l10n.newItemLess : l10n.newItemMore),
              ),
            ],
          ),
          // WHOLESALE: the price typed for a new item is the price of the
          // sale's level; one tick makes it the Retail price as well.
          if (alsoRetailLabel != null && !_dontSave)
            InkWell(
              key: const ValueKey('new-item-also-retail'),
              onTap: () => setState(() => _alsoRetail = !_alsoRetail),
              child: Row(
                children: [
                  Checkbox(
                    value: _alsoRetail,
                    onChanged: (value) =>
                        setState(() => _alsoRetail = value ?? false),
                  ),
                  Flexible(
                    child: Text(
                      alsoRetailLabel,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (_showMore)
            SegmentedButton<ProductKind>(
              key: const ValueKey('new-item-kind'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ProductKind.goods,
                  label: Text(l10n.kindGoods),
                ),
                ButtonSegment(
                  value: ProductKind.service,
                  label: Text(l10n.kindService),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) =>
                  setState(() => _kind = selection.first),
            ),
        ],
        if (sellable.length > 1 && (!_isTypedItem || _showMore)) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _CurrencyPicker(
              currencies: sellable,
              selected: priceCurrency.code,
              locale: locale,
              // The typed number is kept and re-read in the new currency:
              // the user is restating the price, not converting it.
              // Restating the price in another currency is changing it.
              onChanged: (code) => _withPrice(() => setState(() {
                final decimals = ctx.require(code).decimalPlaces;
                final dot = _priceText.indexOf('.');
                if (dot >= 0 && _priceText.length - dot - 1 > decimals) {
                  _priceText = decimals == 0
                      ? _priceText.substring(0, dot)
                      : _priceText.substring(0, dot + 1 + decimals);
                }
                _priceCurrencyCode = code;
              })),
            ),
          ),
        ],
        if (!_isTypedItem)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              updatesProductPrice
                  ? l10n.unitPriceUpdatesProduct
                  : l10n.unitPriceThisSaleOnly,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.lineTotalLabel,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (priceCurrency.code != invoiceCurrency.code &&
                        priceMinor != null)
                      FitOneLine(
                        style: theme.textTheme.bodySmall,
                        child: Text(
                          formatMinor(
                            priceMinor,
                            decimals: priceCurrency.decimalPlaces,
                            locale: locale,
                            symbol: priceCurrency.code,
                          ),
                          key: const ValueKey('qty-line-price'),
                          textDirection: TextDirection.ltr,
                          maxLines: 1,
                          softWrap: false,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // The total, like the fields: one LTR unit, scaled down to
              // fit rather than cut ("15,000,000 ل.س" on a narrow phone).
              Expanded(
                flex: 3,
                child: FitOneLine(
                  key: const ValueKey('qty-line-total-fit'),
                  style: lineTotalStyle,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    formatMinor(
                      lineTotal,
                      decimals: invoiceCurrency.decimalPlaces,
                      locale: locale,
                      symbol: invoiceCurrency.symbol.isEmpty
                          ? invoiceCurrency.code
                          : invoiceCurrency.symbol,
                    ),
                    key: const ValueKey('qty-line-total'),
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    softWrap: false,
                    style: lineTotalStyle,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset
                in kind == ProductKind.goods
                    ? const [250, 500, 1000, 2000]
                    : const [1000, 2000, 3000, 5000])
              OutlinedButton(
                key: ValueKey('qty-preset-$preset'),
                onPressed: () => setState(() {
                  _active = _Field.qty;
                  _pristine[_Field.qty] = false;
                  _qtyText = quantityToPlainText(preset);
                }),
                child: Text(formatQuantity(preset, locale: locale)),
              ),
          ],
        ),
      ],
    );
  }
}

/// Between the quantity presets and the keypad.
const double _keypadGap = 8;

/// What scrolls above the sheet's pinned buttons.
///
/// Upright it is [upright] — the form with the keypad under it, exactly as
/// it always was. On a phone held sideways ([isSidewaysPhone]) the keypad
/// stands BESIDE the form: there are some 250 dp under the status bar and
/// above the buttons, room for the form or for the keypad but never for
/// both, and digits the seller has to scroll to for every item are no
/// keypad. Only the form scrolls; the keypad keeps its side (the end side,
/// under the right thumb in English and Turkish) and takes the height there
/// is. Only where even its smallest keys do not fit — a system keyboard
/// raised over the sheet — does it scroll too, on its own.
class _SidewaysSheet extends StatelessWidget {
  const _SidewaysSheet({
    required this.sideways,
    required this.maxHeight,
    required this.padding,
    required this.form,
    required this.keypad,
    required this.upright,
  });

  final bool sideways;

  /// The height there is for the scrolling part.
  final double maxHeight;
  final EdgeInsets padding;
  final Widget form;

  /// The keypad for a height.
  final NumberPad Function(double padHeight) keypad;
  final Widget Function(Widget form) upright;

  @override
  Widget build(BuildContext context) {
    if (!sideways) return upright(form);
    final padHeight = (maxHeight - padding.vertical).clamp(
      NumberPad.minHeight,
      NumberPad.height,
    );
    return LayoutBuilder(
      builder: (context, sheet) {
        // Two fifths for the keypad: the form keeps the width it has on a
        // small phone held upright.
        final padWidth = ((sheet.maxWidth - padding.horizontal) * 0.4).clamp(
          180.0,
          260.0,
        );
        return Padding(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('qty-sheet-scroll'),
                  child: form,
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: padWidth,
                child: SingleChildScrollView(
                  key: const ValueKey('qty-sheet-keypad-scroll'),
                  child: keypad(padHeight),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Lays out [top] at its natural height, then gives [keypad] what is left of
/// [availableHeight] — never more than [maxKeypadHeight], never less than
/// [minKeypadHeight]. When even the smallest keypad does not fit, the whole
/// is taller than [availableHeight] and the scroll view around it scrolls.
///
/// One layout pass, no measuring frame: the keys never jump after the sheet
/// has appeared.
class KeypadFit extends MultiChildRenderObjectWidget {
  KeypadFit({
    super.key,
    required this.availableHeight,
    required this.minKeypadHeight,
    required this.maxKeypadHeight,
    required Widget top,
    required Widget keypad,
  }) : super(children: [top, keypad]);

  final double availableHeight;
  final double minKeypadHeight;
  final double maxKeypadHeight;

  @override
  RenderKeypadFit createRenderObject(BuildContext context) => RenderKeypadFit(
    availableHeight: availableHeight,
    minKeypadHeight: minKeypadHeight,
    maxKeypadHeight: maxKeypadHeight,
  );

  @override
  void updateRenderObject(BuildContext context, RenderKeypadFit renderObject) {
    renderObject
      ..availableHeight = availableHeight
      ..minKeypadHeight = minKeypadHeight
      ..maxKeypadHeight = maxKeypadHeight;
  }
}

class _KeypadFitParentData extends ContainerBoxParentData<RenderBox> {}

/// The render object of [KeypadFit].
class RenderKeypadFit extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _KeypadFitParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _KeypadFitParentData> {
  RenderKeypadFit({
    required this._availableHeight,
    required this._minKeypadHeight,
    required this._maxKeypadHeight,
  });

  double _availableHeight;
  set availableHeight(double value) {
    if (value == _availableHeight) return;
    _availableHeight = value;
    markNeedsLayout();
  }

  double _minKeypadHeight;
  set minKeypadHeight(double value) {
    if (value == _minKeypadHeight) return;
    _minKeypadHeight = value;
    markNeedsLayout();
  }

  double _maxKeypadHeight;
  set maxKeypadHeight(double value) {
    if (value == _maxKeypadHeight) return;
    _maxKeypadHeight = value;
    markNeedsLayout();
  }

  /// The keypad's height under a top part [topHeight] tall.
  double keypadHeightFor(double topHeight) {
    final room = _availableHeight - topHeight;
    if (room.isNaN) return _maxKeypadHeight;
    return room.clamp(_minKeypadHeight, _maxKeypadHeight);
  }

  RenderBox get _top => firstChild!;
  RenderBox get _keypad => childAfter(firstChild!)!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _KeypadFitParentData) {
      child.parentData = _KeypadFitParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    _top.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final topHeight = _top.size.height;
    final keypadHeight = keypadHeightFor(topHeight);
    _keypad.layout(
      BoxConstraints.tightFor(width: width, height: keypadHeight),
      parentUsesSize: true,
    );
    (_top.parentData! as _KeypadFitParentData).offset = Offset.zero;
    (_keypad.parentData! as _KeypadFitParentData).offset = Offset(0, topHeight);
    size = constraints.constrain(Size(width, topHeight + keypadHeight));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final topHeight = _top
        .getDryLayout(BoxConstraints.tightFor(width: width))
        .height;
    return constraints.constrain(
      Size(width, topHeight + keypadHeightFor(topHeight)),
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _top.getMinIntrinsicWidth(double.infinity),
    _keypad.getMinIntrinsicWidth(double.infinity),
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _top.getMaxIntrinsicWidth(double.infinity),
    _keypad.getMaxIntrinsicWidth(double.infinity),
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      _top.getMinIntrinsicHeight(width) + _minKeypadHeight;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _top.getMaxIntrinsicHeight(width) + _maxKeypadHeight;

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// WHOLESALE: the units a product with packages is sold by — its base unit
/// first, then each package with its factor ("كرتونة × 12") — as the same
/// row of chips. Picking one prices the line (see `_selectPackage`).
class _PackageChips extends StatelessWidget {
  const _PackageChips({
    required this.catalog,
    required this.selectedPackageId,
    required this.locale,
    required this.noneLabel,
    required this.onChanged,
  });

  final SheetPricing catalog;
  final int? selectedPackageId;
  final String locale;
  final String noneLabel;

  /// Null = the base unit.
  final ValueChanged<ProductPackage?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const ValueKey('unit-chips'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          ChoiceChip(
            key: const ValueKey('package-chip-base'),
            label: Text(catalog.baseUnitName ?? noneLabel),
            selected: selectedPackageId == null,
            onSelected: (_) => onChanged(null),
          ),
          for (final package in catalog.pricing.packages) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey('package-chip-${package.id}'),
              label: Text(
                '${catalog.unitNames[package.unitId] ?? ''} × '
                '${formatQuantity(package.factorThousandths, locale: locale)}',
              ),
              selected: package.id == selectedPackageId,
              onSelected: (_) => onChanged(package),
            ),
          ],
        ],
      ),
    );
  }
}

/// The units as one horizontally scrollable row of chips, the selected one
/// highlighted. The last chip clears the unit (a line with nothing to write
/// in the unit column of the invoice).
class _UnitChips extends StatelessWidget {
  const _UnitChips({
    required this.units,
    required this.selectedId,
    required this.locale,
    required this.noneLabel,
    required this.onChanged,
  });

  final List<Unit> units;
  final int? selectedId;
  final String locale;
  final String noneLabel;

  /// Null = no unit.
  final ValueChanged<Unit?> onChanged;

  @override
  Widget build(BuildContext context) {
    // No fixed height: a large system font makes the chips taller and the row
    // grows with them (the sheet itself scrolls).
    return SingleChildScrollView(
      key: const ValueKey('unit-chips'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          for (final unit in units) ...[
            ChoiceChip(
              key: ValueKey('unit-chip-${unit.id}'),
              label: Text(unit.nameFor(locale)),
              selected: unit.id == selectedId,
              onSelected: (_) => onChanged(unit),
            ),
            const SizedBox(width: 8),
          ],
          ChoiceChip(
            key: const ValueKey('unit-chip-none'),
            label: Text(noneLabel),
            selected: selectedId == null,
            onSelected: (_) => onChanged(null),
          ),
        ],
      ),
    );
  }
}

class _ValueField extends StatelessWidget {
  const _ValueField({
    required this.fieldKey,
    required this.label,
    required this.value,
    this.suffix,
    required this.selected,
    this.valueSelected = false,
    this.muted = false,
    required this.invalid,
    required this.onTap,
  });

  /// Names this field's keys: 'qty' gives `qty-field` to tap, `qty-value`
  /// for the number shown and `qty-selected` while it is highlighted.
  final String fieldKey;

  final String label;
  final String value;
  final String? suffix;

  /// The keypad types into this field.
  final bool selected;

  /// The value is still the one the field opened with and the next key
  /// replaces it: it is drawn highlighted, like selected text.
  final bool valueSelected;

  /// The value is a placeholder (nothing typed yet): shown greyed.
  final bool muted;
  final bool invalid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final borderColor = invalid
        ? theme.colorScheme.error
        : selected
        ? theme.colorScheme.primary
        : theme.dividerColor;
    // Only the field the keypad types into can show a selected value.
    final highlight = selected && valueSelected;
    final valueStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.bold,
    );
    return InkWell(
      key: ValueKey('$fieldKey-field'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            // THE VALUE IS NEVER CUT. The number and its currency (or unit)
            // are one left-to-right unit — "20.00 $" in Arabic too, never a
            // "$" thrown to the far side — and a number too long for the
            // field is drawn smaller instead of losing digits: "20.00" once
            // showed as "…20." on a phone.
            FitOneLine(
              key: ValueKey('$fieldKey-fit'),
              style: valueStyle,
              padding: const EdgeInsets.symmetric(vertical: 1),
              alignment: AlignmentDirectional.centerStart,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    // Highlighted like selected text while the next key
                    // still replaces it, so the seller can see that typing
                    // wipes this number instead of adding to it.
                    Container(
                      key: highlight ? ValueKey('$fieldKey-selected') : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: highlight
                          ? BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            )
                          : null,
                      child: Text(
                        value,
                        key: ValueKey('$fieldKey-value'),
                        maxLines: 1,
                        softWrap: false,
                        style: valueStyle?.copyWith(
                          color: highlight
                              ? theme.colorScheme.onPrimaryContainer
                              : muted
                              ? theme.colorScheme.outline
                              : null,
                        ),
                      ),
                    ),
                    if (suffix != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        suffix!,
                        key: ValueKey('$fieldKey-suffix'),
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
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

class _CurrencyPicker extends StatelessWidget {
  const _CurrencyPicker({
    required this.currencies,
    required this.selected,
    required this.locale,
    required this.onChanged,
  });

  final List<Currency> currencies;
  final String selected;
  final String locale;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButton<String>(
      value: currencies.any((c) => c.code == selected) ? selected : null,
      underline: const SizedBox.shrink(),
      // The name of a currency plus the arrow is wider than a narrow phone at
      // a large system font: the menu's rows ellipsize instead of overflowing.
      isExpanded: true,
      items: [
        for (final currency in currencies)
          DropdownMenuItem(
            value: currency.code,
            child: Text(
              '${currency.code} · ${currency.nameFor(locale)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (code) {
        if (code != null) onChanged(code);
      },
    );
  }
}
