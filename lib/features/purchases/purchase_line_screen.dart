import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';

import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/numeric_input.dart';
import '../../domain/models/pricing.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/unit.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_widgets.dart' show AmountField, DateRow;
import '../stock/stock_dialogs.dart' show StockQtyField;
import '../stock/stock_text.dart' show stockQty;
import 'purchase_providers.dart';

/// What a [PurchaseLineScreen] pops.
class PurchaseLineResult {
  const PurchaseLineResult(this.line, {this.next = false});

  /// Null = take the line off the delivery.
  final PurchaseLine? line;

  /// "Save and scan the next one".
  final bool next;
}

/// What the line page has to know about a product, read before it opens.
class PurchaseLineFacts {
  const PurchaseLineFacts({
    this.packages = const [],
    this.units = const {},
    this.askShelf = false,
  });

  final List<ProductPackage> packages;
  final Map<int, Unit> units;

  /// The product's stock is kept and nobody has counted it: "in the shop
  /// before this delivery" is asked (design §4.2).
  final bool askShelf;
}

/// ONE LINE OF A DELIVERY (app 2.0.1, docs/inventory-design.md §8.2): how
/// many — in pieces, or in a package —, how many came free, what one costs
/// (of the package or of the piece; the other one is shown), a discount on
/// the line, an expiry date.
///
/// The price fields are only there for whoever may see costs ([costs]).
class PurchaseLineScreen extends ConsumerStatefulWidget {
  const PurchaseLineScreen({
    super.key,
    required this.line,
    required this.currencyCode,
    required this.facts,
    required this.costs,
    this.isNew = false,
    this.canScan = false,
  });

  final PurchaseLine line;
  final String currencyCode;
  final PurchaseLineFacts facts;
  final bool costs;
  final bool isNew;

  /// "Save and scan" is offered.
  final bool canScan;

  @override
  ConsumerState<PurchaseLineScreen> createState() => _PurchaseLineScreenState();
}

class _PurchaseLineScreenState extends ConsumerState<PurchaseLineScreen> {
  late int? _packageId = widget.line.packageId;
  late int? _factor = widget.line.packageFactorThousandths;
  late String? _unitName = widget.line.unitName;
  late bool _perPiece = widget.line.pricePerPiece;
  late DateTime? _expires = widget.line.expiresAt;

  late final _qty = TextEditingController(
    text: widget.line.qtyThousandths == 0
        ? ''
        : quantityToInputText(widget.line.qtyThousandths),
  );
  late final _free = TextEditingController(
    text: widget.line.freeThousandths == 0
        ? ''
        : quantityToInputText(widget.line.freeThousandths),
  );
  late final _price = TextEditingController(text: _money(widget.line.priceMinor));
  late final _discount = TextEditingController(
    text: widget.line.discountMinor == 0 ? '' : _money(widget.line.discountMinor),
  );
  late final _shelf = TextEditingController(
    text: widget.line.shelfThousandths == null
        ? ''
        : quantityToInputText(widget.line.shelfThousandths!),
  );
  String? _qtyError;
  String? _freeError;
  String? _priceError;
  String? _discountError;
  String? _shelfError;

  int get _decimals => ref.read(anyMoneyProvider).decimals(widget.currencyCode);

  String _money(int? minor) =>
      minor == null ? '' : minorToInputText(minor, decimals: _decimals);

  @override
  void dispose() {
    _qty.dispose();
    _free.dispose();
    _price.dispose();
    _discount.dispose();
    _shelf.dispose();
    super.dispose();
  }

  /// A quantity field that may stay empty: null = cannot be read.
  static int? _quantity(String text, {int whenEmpty = 0}) {
    if (text.trim().isEmpty) return whenEmpty;
    final qty = parseQuantityThousandths(text);
    return qty == null || qty < 0 ? null : qty;
  }

  int? _amount(String text) => parseAmountMinor(text, decimals: _decimals);

  /// The line as it is typed right now, for the totals under the fields;
  /// what cannot be read is left out.
  PurchaseLine get _typed => widget.line.copyWith(
        packageId: () => _packageId,
        packageFactorThousandths: () => _factor,
        unitName: () => _unitName,
        qtyThousandths: _quantity(_qty.text) ?? 0,
        freeThousandths: _quantity(_free.text) ?? 0,
        priceMinor: () => _price.text.trim().isEmpty
            ? (widget.costs ? null : widget.line.priceMinor)
            : _amount(_price.text),
        pricePerPiece: _perPiece && _factor != null,
        discountMinor:
            _discount.text.trim().isEmpty ? 0 : _amount(_discount.text) ?? 0,
        expiresAt: () => _expires,
        shelfThousandths: () =>
            _shelf.text.trim().isEmpty ? null : _quantity(_shelf.text),
      );

  void _save({bool next = false}) {
    final l10n = AppLocalizations.of(context);
    final qty = _quantity(_qty.text);
    final free = _quantity(_free.text);
    final price = _price.text.trim().isEmpty ? 0 : _amount(_price.text);
    final discount =
        _discount.text.trim().isEmpty ? 0 : _amount(_discount.text);
    final shelf = _quantity(_shelf.text);
    setState(() {
      _freeError = free == null ? l10n.stkQtyInvalid : null;
      _qtyError = qty == null || (qty == 0 && (free ?? 0) == 0)
          ? l10n.stkQtyInvalid
          : null;
      _priceError = price == null ? l10n.costInvalid : null;
      _discountError = discount == null ? l10n.amountInvalid : null;
      _shelfError = shelf == null ? l10n.stkQtyInvalid : null;
    });
    if (_freeError != null ||
        _qtyError != null ||
        _priceError != null ||
        _discountError != null ||
        _shelfError != null) {
      return;
    }
    Navigator.of(context).pop(PurchaseLineResult(_typed, next: next));
  }

  /// The unit the goods came in: the product's own (null) or a package.
  void _choose(ProductPackage? package) => setState(() {
        _packageId = package?.id;
        _factor = package?.factorThousandths;
        _unitName = package == null
            ? widget.line.baseUnitName
            : widget.facts.units[package.unitId]
                ?.nameFor(ref.read(appLocaleProvider).languageCode);
        if (package == null) _perPiece = false;
      });


  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(anyMoneyProvider);
    final line = _typed;
    final base = widget.line.baseUnitName ?? '';
    final baseShown = _shownUnit(base, locale);
    final unit = _packageId == null && _factor == null
        ? baseShown
        : _shownUnit(_unitName ?? '', locale);
    final packages = widget.facts.packages;
    final perPiece = _perPiece && _factor != null;
    final total = line.totalMinor;
    // The other price: of one piece when the carton's is typed, of the
    // carton when the piece's is.
    final other = perPiece ? line.unitPriceMinor : line.piecePriceMinor;
    final changed = widget.line.packageFactorThousandths != null &&
        !packages.any((package) => package.id == widget.line.packageId);

    InputDecoration box(String label, {String? error, String? suffix}) =>
        InputDecoration(
          labelText: label,
          errorText: error,
          errorMaxLines: 3,
          suffixText: suffix,
          border: const OutlineInputBorder(),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.line.name),
        actions: [
          if (!widget.isNew)
            IconButton(
              key: const ValueKey('purchase-line-remove'),
              tooltip: l10n.purRemoveLine,
              icon: const Icon(Icons.delete_outline),
              onPressed: () =>
                  Navigator.of(context).pop(const PurchaseLineResult(null)),
            ),
        ],
      ),
      body: ListView(
        key: const ValueKey('purchase-line'),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (packages.isNotEmpty || changed) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  key: const ValueKey('purchase-unit-base'),
                  label: Text(baseShown.isEmpty ? l10n.purPiece : baseShown),
                  selected: _factor == null,
                  onSelected: (_) => _choose(null),
                ),
                // The package it came in is not the product's any more.
                if (changed && _packageId == widget.line.packageId)
                  ChoiceChip(
                    label: Text(unit),
                    selected: _factor != null,
                    onSelected: (_) {},
                  ),
                for (final package in packages)
                  ChoiceChip(
                    key: ValueKey('purchase-unit-${package.id}'),
                    label: Text(
                      '${widget.facts.units[package.unitId]?.nameFor(locale) ?? ''} '
                      '(${stockQty(package.factorThousandths, baseShown, locale: locale)})',
                    ),
                    selected: _packageId == package.id,
                    onSelected: (_) => _choose(package),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          StockQtyField(
            key: const ValueKey('purchase-qty'),
            controller: _qty,
            label: l10n.stkHowMany,
            unitName: unit,
            errorText: _qtyError,
            onChanged: (_) => setState(() => _qtyError = null),
            onSubmitted: widget.costs ? null : _save,
          ),
          if (widget.costs) ...[
            const SizedBox(height: 16),
            if (_factor != null) ...[
              SegmentedButton<bool>(
                key: const ValueKey('purchase-price-of'),
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(l10n.purPriceOf(unit)),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(
                      l10n.purPriceOf(
                        baseShown.isEmpty ? l10n.purPiece : baseShown,
                      ),
                    ),
                  ),
                ],
                selected: {perPiece},
                onSelectionChanged: (choice) =>
                    setState(() => _perPiece = choice.first),
              ),
              const SizedBox(height: 8),
            ],
            AmountField(
              key: const ValueKey('purchase-price'),
              controller: _price,
              label: l10n.purBuyingPrice,
              currencyLabel: money.label(widget.currencyCode),
              errorText: _priceError,
              helperText: other == null || _factor == null
                  ? null
                  : l10n.purIsFor(
                      money(other, widget.currencyCode),
                      perPiece
                          ? unit
                          : (baseShown.isEmpty ? l10n.purPiece : baseShown),
                    ),
              onChanged: (_) => setState(() => _priceError = null),
              onSubmitted: (_) => _save(),
            ),
          ],
          const SizedBox(height: 16),
          SelectAllOnFocus(
            controller: _free,
            child: TextField(
              key: const ValueKey('purchase-free'),
              controller: _free,
              textInputAction: TextInputAction.next,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _freeError = null),
              decoration: box(l10n.purFree, error: _freeError, suffix: unit),
            ),
          ),
          if (widget.costs) ...[
            const SizedBox(height: 16),
            AmountField(
              key: const ValueKey('purchase-line-discount'),
              controller: _discount,
              label: l10n.purLineDiscount,
              currencyLabel: money.label(widget.currencyCode),
              errorText: _discountError,
              onChanged: (_) => setState(() => _discountError = null),
            ),
          ],
          if (widget.line.kind == ProductKind.goods) ...[
            const SizedBox(height: 16),
            DateRow(
              key: const ValueKey('purchase-expires'),
              label: l10n.purExpires,
              value: _expires,
              placeholder: l10n.purNoDate,
              onChanged: (day) => setState(() => _expires = day),
              onCleared: () => setState(() => _expires = null),
            ),
          ],
          if (widget.facts.askShelf) ...[
            const SizedBox(height: 16),
            StockQtyField(
              key: const ValueKey('purchase-shelf'),
              controller: _shelf,
              label: l10n.purShelfBefore,
              unitName: baseShown,
              autofocus: false,
              errorText: _shelfError,
              onChanged: (_) => setState(() => _shelfError = null),
            ),
            const SizedBox(height: 4),
            Text(l10n.purShelfHint, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 16),
          if (_factor != null || line.freeThousandths > 0)
            Text(
              l10n.stkIsInAll(
                stockQty(line.baseThousandths, baseShown, locale: locale),
              ),
              key: const ValueKey('purchase-line-all'),
              textAlign: TextAlign.center,
            ),
          if (widget.costs && total != null)
            Text(
              '${l10n.totalLabel}: ${money(total, widget.currencyCode)}',
              key: const ValueKey('purchase-line-total'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('purchase-line-save'),
                  onPressed: _save,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(l10n.save),
                  ),
                ),
              ),
              if (widget.canScan && featureOn(Feature.barcode)) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('purchase-line-next'),
                    onPressed: () => _save(next: true),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        l10n.stkSaveScan,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  /// A stored unit name in the language of the screen, where a unit of the
  /// shop is still called so.
  String _shownUnit(String stored, String locale) {
    for (final unit in widget.facts.units.values) {
      if (unit.nameAr == stored || unit.nameEn == stored) {
        return unit.nameFor(locale);
      }
    }
    return stored;
  }
}
