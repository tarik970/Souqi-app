/// A saved sale. Every row here is a SNAPSHOT: product names, codes, units,
/// prices, the invoice currency and every exchange rate used. Changing a
/// product's price or a currency's rate later never alters a saved invoice.
library;

import '../../core/format/series_number.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/normalize.dart';
import 'cart.dart';
import 'pricing.dart';
import 'product.dart';
import 'profit.dart';
import 'tax.dart';

/// The cart holds a product marked "requires customer account" and the sale
/// has no account attached. The sale screen blocks Save before it gets this
/// far; this is the rule itself, so nothing else can save such a sale either.
class AccountRequiredException implements Exception {
  const AccountRequiredException(this.productName);

  /// The first product that needs the account.
  final String productName;

  @override
  String toString() =>
      'AccountRequiredException: "$productName" requires a customer account';
}

/// The invoice total in one extra currency, with the rate used.
class InvoiceExtraTotal {
  const InvoiceExtraTotal({
    required this.currencyCode,
    required this.rate,
    required this.totalMinor,
  });

  final String currencyCode;
  final RateFraction rate;
  final int totalMinor;
}

class InvoiceItem {
  const InvoiceItem({
    this.id,
    this.productId,
    required this.productName,
    this.productCode,
    required this.kind,
    this.unitName,
    required this.qtyThousandths,
    required this.origUnitPriceMinor,
    required this.origCurrencyCode,
    required this.origRate,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
    this.saveAsProduct = false,
    this.unitId,
    this.updateProductPrice = false,
    this.newProductBarcode,
    this.priceSource,
    this.packageId,
    this.packageFactorThousandths,
    this.baseQtyThousandths,
    this.baseUnitName,
    this.priceLevelId,
    this.alsoSetRetail = false,
    this.taxRateBp,
    this.cost,
    this.netBaseMinor,
    this.locationId,
  });

  // --- Cost & profit (app 1.2.0; snapshots written by the repository) -----

  /// What this line cost the shop, as it was when the sale was saved. Null
  /// = cost unknown (and on every line from before version 12): the line is
  /// left out of the profit.
  final CostSnapshot? cost;

  /// The line's net revenue in the BASE currency: its total less its share
  /// of the invoice discount, without the tax. Null on a draft and on a
  /// line from before version 12.
  final int? netBaseMinor;

  /// Net revenue − cost, in the base currency; null when either is unknown.
  int? get profitBaseMinor => cost == null || netBaseMinor == null
      ? null
      : netBaseMinor! - cost!.baseMinor;

  /// This stored line with its cost and net-revenue snapshots.
  InvoiceItem withProfit({CostSnapshot? cost, int? netBaseMinor}) =>
      InvoiceItem(
        id: id,
        productId: productId,
        productName: productName,
        productCode: productCode,
        kind: kind,
        unitName: unitName,
        qtyThousandths: qtyThousandths,
        origUnitPriceMinor: origUnitPriceMinor,
        origCurrencyCode: origCurrencyCode,
        origRate: origRate,
        unitPriceMinor: unitPriceMinor,
        lineTotalMinor: lineTotalMinor,
        priceSource: priceSource,
        packageId: packageId,
        packageFactorThousandths: packageFactorThousandths,
        baseQtyThousandths: baseQtyThousandths,
        baseUnitName: baseUnitName,
        taxRateBp: taxRateBp,
        cost: cost,
        netBaseMinor: netBaseMinor,
        locationId: locationId,
      );

  final int? id;

  /// The place this line took its goods from, where that is another than the
  /// invoice's own (app 2.0.5); null = the invoice's.
  final int? locationId;

  /// The tax rate this line was sold at, in basis points (2000 = 20 %): a
  /// snapshot of the product's rate — or the shop's default — at the sale.
  /// Null on a sale made with the tax off (and on every invoice from
  /// before version 11).
  final int? taxRateBp;

  // --- Wholesale (snapshots; all null on a line sold without them) --------

  /// Where the unit price came from: the sale's level, the customer's
  /// special price, or the seller's own hand. Null = not recorded (price
  /// levels off, or an invoice from before version 10).
  final PriceSource? priceSource;

  /// The package this line was sold by; [unitName] is then the package's
  /// name, [qtyThousandths] the number of packages and the unit price the
  /// price of one package.
  final int? packageId;

  /// Base units in one package, in thousandths.
  final int? packageFactorThousandths;

  /// The same quantity in the product's BASE unit ([baseUnitName]) — what
  /// the statistics count. Null for a line not sold by the package.
  final int? baseQtyThousandths;
  final String? baseUnitName;

  /// Sold by the package.
  bool get isPackage => packageFactorThousandths != null;

  /// What the statistics count: base units.
  int get countedQtyThousandths => baseQtyThousandths ?? qtyThousandths;

  /// Catalog instruction (see below): the level whose price a changed or
  /// new price is written to. Null = Retail.
  final int? priceLevelId;

  /// Catalog instruction: a NEW product priced at a level above Retail gets
  /// the same price as its Retail price too.
  final bool alsoSetRetail;

  /// Null for an item sold without saving a product, or once the product is
  /// hard-deleted.
  final int? productId;

  // --- Catalog instructions --------------------------------------------
  // What saving the invoice should do to the product catalog for this line.
  // They only travel from the cart to InvoiceRepository.save, which carries
  // them out in the invoice's own transaction; they are never stored and are
  // always false / null on an invoice read back from the database.

  /// [productId] is null and the item should become a product: on save it is
  /// linked to an existing product with the same normalized name, or a new
  /// product is created from this line.
  final bool saveAsProduct;

  /// Unit of the product to create (GOODS only).
  final int? unitId;

  /// Set the product's saved price to [origUnitPriceMinor] on save, provided
  /// the product is priced in [origCurrencyCode].
  final bool updateProductPrice;

  /// The barcode the product made from this line gets (an item started
  /// from an unknown barcode).
  final String? newProductBarcode;

  final String productName;
  final String? productCode;
  final ProductKind kind;
  final String? unitName;
  final int qtyThousandths;

  /// The price as entered, in its own currency, with that currency's rate to
  /// base at sale time.
  final int origUnitPriceMinor;
  final String origCurrencyCode;
  final RateFraction origRate;

  /// The same price converted into the invoice currency and rounded on its
  /// own — for display and printing only.
  final int unitPriceMinor;

  /// The line total in the invoice currency: price × quantity × rate with a
  /// single rounding step, NOT [unitPriceMinor] × quantity. Across currencies
  /// the two differ, and this one is the honest amount owed.
  final int lineTotalMinor;

  /// The stored form of this item: its database [id] and the product it ended
  /// up linked to. The catalog instructions are dropped — they are done.
  InvoiceItem saved({required int id, required int? productId}) => InvoiceItem(
        id: id,
        productId: productId,
        productName: productName,
        productCode: productCode,
        kind: kind,
        unitName: unitName,
        qtyThousandths: qtyThousandths,
        origUnitPriceMinor: origUnitPriceMinor,
        origCurrencyCode: origCurrencyCode,
        origRate: origRate,
        unitPriceMinor: unitPriceMinor,
        lineTotalMinor: lineTotalMinor,
        priceSource: priceSource,
        packageId: packageId,
        packageFactorThousandths: packageFactorThousandths,
        baseQtyThousandths: baseQtyThousandths,
        baseUnitName: baseUnitName,
        taxRateBp: taxRateBp,
        locationId: locationId,
      );

  Map<String, Object?> toRow({required int invoiceId, required int sortOrder}) =>
      {
        'invoice_id': invoiceId,
        'product_id': productId,
        'sort_order': sortOrder,
        'product_name': productName,
        // The search/grouping index beside the snapshot, never instead of it.
        'product_name_norm': normalizeName(productName),
        'product_code': productCode,
        'kind': kind.db,
        'unit_name': unitName,
        'qty_thousandths': qtyThousandths,
        'orig_unit_price_minor': origUnitPriceMinor,
        'orig_currency_code': origCurrencyCode,
        'orig_rate_num': origRate.numerator,
        'orig_rate_den': origRate.denominator,
        'unit_price_minor': unitPriceMinor,
        'line_total_minor': lineTotalMinor,
        'price_source': priceSource?.db,
        'package_id': packageId,
        'package_factor_thousandths': packageFactorThousandths,
        'base_qty_thousandths': baseQtyThousandths,
        'base_unit_name': baseUnitName,
        'tax_rate_bp': taxRateBp,
        ...?cost?.toRow(),
        'net_base_minor': netBaseMinor,
      };

  static InvoiceItem fromMap(Map<String, Object?> map) => InvoiceItem(
        id: map['id'] as int?,
        productId: map['product_id'] as int?,
        productName: map['product_name'] as String,
        productCode: map['product_code'] as String?,
        kind: ProductKind.fromDb(map['kind'] as String),
        unitName: map['unit_name'] as String?,
        qtyThousandths: map['qty_thousandths'] as int,
        origUnitPriceMinor: map['orig_unit_price_minor'] as int,
        origCurrencyCode: map['orig_currency_code'] as String,
        origRate: RateFraction(
          map['orig_rate_num'] as int,
          map['orig_rate_den'] as int,
        ),
        unitPriceMinor: map['unit_price_minor'] as int,
        lineTotalMinor: map['line_total_minor'] as int,
        priceSource: PriceSource.fromDb(map['price_source'] as String?),
        packageId: map['package_id'] as int?,
        packageFactorThousandths: map['package_factor_thousandths'] as int?,
        baseQtyThousandths: map['base_qty_thousandths'] as int?,
        baseUnitName: map['base_unit_name'] as String?,
        taxRateBp: map['tax_rate_bp'] as int?,
        cost: CostSnapshot.fromRow(map),
        netBaseMinor: map['net_base_minor'] as int?,
        locationId: map['location_id'] as int?,
      );
}

class Invoice {
  const Invoice({
    this.id,
    this.invoiceNo = 0,
    required this.createdAt,
    required this.currencyCode,
    required this.baseCurrencyCode,
    required this.rate,
    required this.subtotalMinor,
    this.discountType,
    this.discountValue,
    this.discountMinor = 0,
    required this.totalMinor,
    required this.totalBaseMinor,
    this.extraTotals = const [],
    this.customerId,
    this.customerName,
    this.customerPhone,
    this.accountId,
    this.accountNumber,
    this.accountProvider,
    this.note,
    this.items = const [],
    this.paidMinor,
    this.creditUsedMinor,
    this.prevBalanceBaseMinor,
    this.newBalanceBaseMinor,
    this.voidedAt,
    this.voidReason,
    this.priceLevelId,
    this.priceLevelName,
    this.customerAddress,
    this.tax,
    this.taxBaseMinor = 0,
    this.fromArchive = false,
    this.seriesPrefix,
    this.cashierName,
  });

  final int? id;

  // --- This device and who sold (app 1.3.0) --------------------------------
  // Both are written by the database when the invoice is saved (the insert
  // trigger of `SyncSchema`), never by [toRow]; a draft has neither.

  /// The "Device prefix" the number was given with ("B" of "B-123"); null =
  /// none: the number is shown as it always was.
  final String? seriesPrefix;

  /// Who was signed in when the sale was saved, by name — a snapshot, like
  /// the customer's name. Null in a shop without users.
  final String? cashierName;

  /// Read from an ARCHIVE FILE (app 1.2.0), not from the shop's database:
  /// every paper made of it carries the "ARCHIVE" mark, and it has no [id] —
  /// nothing of the shop's own rows (card codes, the ledger) is its. Never
  /// stored. See [copyWith].
  final bool fromArchive;

  // --- Tax (app 1.1.1) -----------------------------------------------------

  /// The tax of this sale per rate, as it was worked out when the sale was
  /// saved; null on a sale made with the tax off. With
  /// [TaxMode.excluded], [totalMinor] is subtotal − discount + the tax.
  final TaxBreakdown? tax;

  /// The tax in the invoice currency. 0 without tax.
  int get taxMinor => tax?.taxMinor ?? 0;

  /// The same share of [totalBaseMinor]: the tax in the BASE currency, for
  /// the statistics ("sales excluding tax").
  final int taxBaseMinor;

  // --- Wholesale -----------------------------------------------------------

  /// The price level the sale was made at, and its name then (a snapshot,
  /// in the invoice language). Null on a sale made without price levels.
  final int? priceLevelId;
  final String? priceLevelName;

  /// The customer's address when the sale was made (A4 documents).
  final String? customerAddress;

  // --- Void ----------------------------------------------------------------
  // A voided invoice is never deleted: it keeps its number and its items and
  // only says that it no longer counts (statistics, reports and totals leave
  // it out). Written by `InvoiceCorrectionRepository.voidInvoice` alone.

  /// When the invoice was voided; null on a live invoice.
  final DateTime? voidedAt;

  /// Why, as it was chosen or typed.
  final String? voidReason;

  bool get isVoided => voidedAt != null;

  /// 0 in a draft; the repository assigns the sequential number on save.
  ///
  /// The number it is STORED under: unique in the whole shop, and what a
  /// lookup, a link and a sort order use. Never shown — see [seriesNo].
  final int invoiceNo;

  /// THE NUMBER A PERSON SEES (app 1.4.0): this invoice's number in its
  /// device's own series — on screens, papers, shared texts, file names and
  /// exports, with [seriesPrefix] in front when the device has one. The
  /// same as [invoiceNo] on the first device of a shop.
  int get seriesNo => seriesNumberOf(invoiceNo);

  final DateTime createdAt;

  /// The invoice currency and its rate to base, snapshotted.
  final String currencyCode;
  final String baseCurrencyCode;
  final RateFraction rate;

  final int subtotalMinor;
  final DiscountType? discountType;

  /// What the user entered: minor units for an amount, basis points for a
  /// percentage. Kept next to the resolved [discountMinor].
  final int? discountValue;
  final int discountMinor;

  final int totalMinor;
  final int totalBaseMinor;
  final List<InvoiceExtraTotal> extraTotals;

  final int? customerId;
  final String? customerName;
  final String? customerPhone;
  final int? accountId;
  final String? accountNumber;
  final String? accountProvider;
  final String? note;

  final List<InvoiceItem> items;

  // --- Payment (debt ledger) ---------------------------------------------
  // Written by InvoiceRepository.save when the sale went through the
  // payment sheet. All null on an invoice saved without it (the debt
  // feature off, or any invoice from before schema version 5), which then
  // prints exactly as it always did.

  /// Money received at the sale, in the invoice currency.
  final int? paidMinor;

  /// How much of the unpaid rest was covered by the customer's credit
  /// balance, in the invoice currency.
  final int? creditUsedMinor;

  /// The customer's balance before and after this sale, in the BASE
  /// currency. Snapshots of what the invoice printed; null without a
  /// customer.
  final int? prevBalanceBaseMinor;
  final int? newBalanceBaseMinor;

  /// What the sale charged to the customer's account: the total less the
  /// money received. 0 for a sale paid in full (and for an old invoice).
  int get chargedMinor => paidMinor == null ? 0 : totalMinor - paidMinor!;

  /// What is still owed for THIS invoice after the money received and the
  /// credit balance used.
  int get remainingMinor => chargedMinor - (creditUsedMinor ?? 0);

  /// The sale was not simply paid in full: the invoice has a payment story
  /// to print (paid / from credit / remaining).
  bool get hasDebtLines => chargedMinor > 0;

  /// Saving this invoice renews the attached account: it is linked to one
  /// and sells at least one SERVICE/CARD item. A customer's account attached
  /// to a sale of goods only (sugar for the man who also has an ADSL line)
  /// is a snapshot on the invoice, not a renewal — it leaves the account's
  /// dates alone.
  bool get renewsAccount =>
      accountId != null &&
      items.any((item) => item.kind == ProductKind.service);

  /// Builds a draft invoice from a cart. Computes the totals itself so the
  /// saved numbers can never drift from what the sale screen showed.
  ///
  /// [updateProductPrices] is the "update product price from sales" setting:
  /// when on, a line whose price the seller changed (and a typed item that
  /// turns out to match an existing product) carries the instruction to
  /// update that product's saved price.
  ///
  /// Throws [StateError] for an empty cart or when a currency in the cart has
  /// no rate yet, and [AccountRequiredException] when the cart holds a
  /// product marked "requires customer account" and no [accountId] is given.
  factory Invoice.fromCart({
    required Cart cart,
    required CurrencyContext ctx,
    required DateTime createdAt,
    bool updateProductPrices = false,
    int? customerId,
    String? customerName,
    String? customerPhone,
    int? accountId,
    String? accountNumber,
    String? accountProvider,
    String? note,
    PriceLevel? priceLevel,
    String? priceLevelName,
    String? customerAddress,
  }) {
    if (cart.isEmpty) {
      throw StateError('cannot save an empty cart');
    }
    if (accountId == null) {
      final needing = cart.linesRequiringAccount;
      if (needing.isNotEmpty) {
        throw AccountRequiredException(needing.first.name);
      }
    }
    final totals = computeCartTotals(cart, ctx);
    if (totals.currenciesNeedingRate.isNotEmpty) {
      final codes = totals.currenciesNeedingRate.map((c) => c.code).join(', ');
      throw StateError('missing exchange rate for $codes');
    }
    return Invoice(
      createdAt: createdAt,
      currencyCode: totals.currency.code,
      baseCurrencyCode: totals.baseCurrency.code,
      rate: totals.currency.rate,
      subtotalMinor: totals.subtotalMinor,
      discountType: cart.discount?.type,
      discountValue: cart.discount?.value,
      discountMinor: totals.discountMinor,
      totalMinor: totals.totalMinor,
      totalBaseMinor: totals.totalBaseMinor,
      tax: totals.tax,
      taxBaseMinor: taxShareMinor(
        partMinor: totals.totalBaseMinor,
        taxMinor: totals.taxMinor,
        totalMinor: totals.totalMinor,
      ),
      extraTotals: [
        for (final extra in totals.extraTotals)
          InvoiceExtraTotal(
            currencyCode: extra.currency.code,
            rate: extra.currency.rate,
            totalMinor: extra.totalMinor,
          ),
      ],
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      accountId: accountId,
      accountNumber: accountNumber,
      accountProvider: accountProvider,
      note: note,
      // [priceLevel] is only given while price levels are on: without it
      // the invoice records neither a level nor where its prices came from.
      priceLevelId: priceLevel?.id,
      priceLevelName: priceLevel == null
          ? null
          : (priceLevelName ?? priceLevel.nameAr),
      customerAddress: customerAddress,
      items: [
        for (final line in totals.lines)
          InvoiceItem(
            priceSource: priceLevel == null
                ? null
                : (line.line.priceSource ??
                    (line.line.productId == null && !line.line.createsProduct
                        ? PriceSource.manual
                        : PriceSource.level)),
            packageId: line.line.packageId,
            packageFactorThousandths: line.line.packageFactorThousandths,
            baseQtyThousandths: line.line.packageFactorThousandths == null
                ? null
                : line.line.baseQtyThousandths,
            baseUnitName: line.line.packageFactorThousandths == null
                ? null
                : line.line.baseUnitName,
            priceLevelId: priceLevel?.id,
            alsoSetRetail: line.line.alsoSetRetail,
            taxRateBp: totals.tax == null
                ? null
                : ctx.tax.rateFor(line.line.taxRateBp),
            productId: line.line.productId,
            locationId: line.line.locationId,
            productName: line.line.name,
            productCode: line.line.code,
            kind: line.line.kind,
            unitName: line.line.unitName,
            qtyThousandths: line.line.qtyThousandths,
            origUnitPriceMinor: line.line.unitPriceMinor,
            origCurrencyCode: line.line.priceCurrencyCode,
            origRate: line.origRate,
            unitPriceMinor: line.unitPriceMinor,
            lineTotalMinor: line.lineTotalMinor,
            saveAsProduct: line.line.createsProduct,
            unitId: line.line.unitId,
            newProductBarcode:
                line.line.createsProduct ? line.line.barcode : null,
            updateProductPrice: updateProductPrices &&
                (line.line.hasPriceOverride ||
                    (line.line.createsProduct && line.line.unitPriceMinor > 0)),
          ),
      ],
    );
  }

  Invoice copyWith({
    int? id,
    int? invoiceNo,
    List<InvoiceItem>? items,
    int? paidMinor,
    int? creditUsedMinor,
    int? prevBalanceBaseMinor,
    int? newBalanceBaseMinor,
    DateTime? voidedAt,
    String? voidReason,
    bool? fromArchive,
    String? seriesPrefix,
    String? cashierName,
  }) =>
      Invoice(
        // An invoice out of an archive file drops its row id.
        id: (fromArchive ?? this.fromArchive) ? null : id ?? this.id,
        fromArchive: fromArchive ?? this.fromArchive,
        invoiceNo: invoiceNo ?? this.invoiceNo,
        createdAt: createdAt,
        currencyCode: currencyCode,
        baseCurrencyCode: baseCurrencyCode,
        rate: rate,
        subtotalMinor: subtotalMinor,
        discountType: discountType,
        discountValue: discountValue,
        discountMinor: discountMinor,
        totalMinor: totalMinor,
        totalBaseMinor: totalBaseMinor,
        extraTotals: extraTotals,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        accountId: accountId,
        accountNumber: accountNumber,
        accountProvider: accountProvider,
        note: note,
        items: items ?? this.items,
        paidMinor: paidMinor ?? this.paidMinor,
        creditUsedMinor: creditUsedMinor ?? this.creditUsedMinor,
        prevBalanceBaseMinor: prevBalanceBaseMinor ?? this.prevBalanceBaseMinor,
        newBalanceBaseMinor: newBalanceBaseMinor ?? this.newBalanceBaseMinor,
        voidedAt: voidedAt ?? this.voidedAt,
        voidReason: voidReason ?? this.voidReason,
        priceLevelId: priceLevelId,
        priceLevelName: priceLevelName,
        customerAddress: customerAddress,
        tax: tax,
        taxBaseMinor: taxBaseMinor,
        seriesPrefix: seriesPrefix ?? this.seriesPrefix,
        cashierName: cashierName ?? this.cashierName,
      );

  /// Row for the `invoices` table. [invoiceNo] is passed separately because
  /// the repository draws it from the counter inside the save transaction.
  Map<String, Object?> toRow({required int invoiceNo}) {
    final extra1 = extraTotals.isNotEmpty ? extraTotals[0] : null;
    final extra2 = extraTotals.length > 1 ? extraTotals[1] : null;
    return {
      'invoice_no': invoiceNo,
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
      'currency_code': currencyCode,
      'base_currency_code': baseCurrencyCode,
      'rate_num': rate.numerator,
      'rate_den': rate.denominator,
      'subtotal_minor': subtotalMinor,
      'discount_type': discountType?.db,
      'discount_value': discountValue,
      'discount_minor': discountMinor,
      'total_minor': totalMinor,
      'total_base_minor': totalBaseMinor,
      'extra1_currency_code': extra1?.currencyCode,
      'extra1_rate_num': extra1?.rate.numerator,
      'extra1_rate_den': extra1?.rate.denominator,
      'extra1_total_minor': extra1?.totalMinor,
      'extra2_currency_code': extra2?.currencyCode,
      'extra2_rate_num': extra2?.rate.numerator,
      'extra2_rate_den': extra2?.rate.denominator,
      'extra2_total_minor': extra2?.totalMinor,
      'customer_id': customerId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'account_id': accountId,
      'account_number': accountNumber,
      'account_provider': accountProvider,
      // Search indexes for the archive; the snapshots above stay verbatim.
      'customer_name_norm':
          customerName == null ? null : normalizeName(customerName!),
      'customer_phone_norm':
          customerPhone == null ? null : normalizePhone(customerPhone!),
      'account_number_norm':
          accountNumber == null ? null : normalizeCode(accountNumber!),
      'note': note,
      'paid_minor': paidMinor,
      'credit_used_minor': creditUsedMinor,
      'prev_balance_base_minor': prevBalanceBaseMinor,
      'new_balance_base_minor': newBalanceBaseMinor,
      'price_level_id': priceLevelId,
      'price_level_name': priceLevelName,
      'customer_address': customerAddress,
      'tax_mode': tax?.mode.db,
      'tax_minor': taxMinor,
      'tax_base_minor': taxBaseMinor,
      'tax_breakdown': tax?.encode(),
    };
  }

  static Invoice fromMap(
    Map<String, Object?> map, {
    List<InvoiceItem> items = const [],
  }) {
    final discountType = map['discount_type'] as String?;
    final extras = <InvoiceExtraTotal>[];
    for (final prefix in ['extra1', 'extra2']) {
      final code = map['${prefix}_currency_code'] as String?;
      if (code == null) continue;
      extras.add(InvoiceExtraTotal(
        currencyCode: code,
        rate: RateFraction(
          map['${prefix}_rate_num'] as int,
          map['${prefix}_rate_den'] as int,
        ),
        totalMinor: map['${prefix}_total_minor'] as int,
      ));
    }
    return Invoice(
      id: map['id'] as int?,
      invoiceNo: map['invoice_no'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at'] as int,
        isUtc: true,
      ),
      currencyCode: map['currency_code'] as String,
      baseCurrencyCode: map['base_currency_code'] as String,
      rate: RateFraction(map['rate_num'] as int, map['rate_den'] as int),
      subtotalMinor: map['subtotal_minor'] as int,
      discountType:
          discountType == null ? null : DiscountType.fromDb(discountType),
      discountValue: map['discount_value'] as int?,
      discountMinor: (map['discount_minor'] as int?) ?? 0,
      totalMinor: map['total_minor'] as int,
      totalBaseMinor: map['total_base_minor'] as int,
      extraTotals: extras,
      customerId: map['customer_id'] as int?,
      customerName: map['customer_name'] as String?,
      customerPhone: map['customer_phone'] as String?,
      accountId: map['account_id'] as int?,
      accountNumber: map['account_number'] as String?,
      accountProvider: map['account_provider'] as String?,
      note: map['note'] as String?,
      items: items,
      paidMinor: map['paid_minor'] as int?,
      creditUsedMinor: map['credit_used_minor'] as int?,
      prevBalanceBaseMinor: map['prev_balance_base_minor'] as int?,
      newBalanceBaseMinor: map['new_balance_base_minor'] as int?,
      voidedAt: map['voided_at'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              map['voided_at'] as int,
              isUtc: true,
            ),
      voidReason: map['void_reason'] as String?,
      priceLevelId: map['price_level_id'] as int?,
      priceLevelName: map['price_level_name'] as String?,
      customerAddress: map['customer_address'] as String?,
      tax: TaxBreakdown.decode(
        TaxMode.fromDb(map['tax_mode'] as String?),
        map['tax_breakdown'] as String?,
      ),
      taxBaseMinor: (map['tax_base_minor'] as int?) ?? 0,
      // As it is shown: a device other than the shop's first never shows a
      // bare number (`shownPrefixOf`).
      seriesPrefix: shownPrefixOf(
        map['series_prefix'] as String?,
        map['invoice_no'] as int?,
      ),
      cashierName: map['cashier_name'] as String?,
    );
  }
}
