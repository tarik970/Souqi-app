/// THE PAPERS OF PURCHASES AND SUPPLIERS (app 2.0.1,
/// docs/inventory-design.md §13.1): the purchase, the goods sent back, the
/// payment to a supplier, the supplier's statement — each on the receipt
/// strip and as an A4 page, in the INVOICE language, through the same
/// pipeline as the papers of the customers.
///
/// A balance is said the way the supplier's books say it: what the shop
/// owes them is THEIR credit ("له").
library;

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../config/wholesale.dart';
import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/purchase_order.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/supplier.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_layout.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../debts/debt_text.dart';
import '../invoice/cashier_line.dart';
import '../invoice/invoice_items_table.dart';
import '../invoice/invoice_text.dart';
import '../invoice/invoice_view.dart';
import '../stock/location_providers.dart' show placeName;
import 'purchase_text.dart';

// ---- What is printed -------------------------------------------------------------

/// A purchase, or goods that went back: head, lines, totals.
class GoodsPaper {
  const GoodsPaper({
    required this.kind,
    required this.no,
    this.prefix,
    this.ofNo,
    this.ofPrefix,
    required this.at,
    required this.supplierName,
    required this.supplierIsCash,
    this.supplierPhone,
    this.supplierAddress,
    this.supplierDocNo,
    this.supplierDocAt,
    this.userName,
    required this.currencyCode,
    required this.lines,
    required this.prices,
    this.discountMinor = 0,
    this.transportMinor = 0,
    this.taxMinor = 0,
    this.subtotalMinor = 0,
    required this.totalMinor,
    this.paidMinor = 0,
    this.method,
    this.note,
    this.voided = false,
    this.place,
  });

  final GoodsPaperKind kind;

  /// Where the goods came in (or went out from) — only in a shop with
  /// several places (app 2.0.2); null prints nothing.
  final StockLocation? place;
  final int no;
  final String? prefix;

  /// Goods back: the purchase they came with.
  final int? ofNo;
  final String? ofPrefix;
  final DateTime at;
  final String supplierName;
  final bool supplierIsCash;
  final String? supplierPhone;
  final String? supplierAddress;
  final String? supplierDocNo;
  final DateTime? supplierDocAt;
  final String? userName;
  final String currencyCode;
  final List<GoodsPaperLine> lines;

  /// FALSE: what things cost is not printed — whoever prints it may not see
  /// it. The paper then is a list of goods.
  final bool prices;
  final int discountMinor;

  /// On the supplier's bill only.
  final int transportMinor;
  final int taxMinor;
  final int subtotalMinor;
  final int totalMinor;

  /// "Paid now" — or, for goods back, what the supplier paid back at once.
  final int paidMinor;
  final PaymentMethod? method;
  final String? note;
  final bool voided;

  factory GoodsPaper.purchase(
    Purchase purchase, {
    required bool prices,
    Supplier? supplier,
    StockLocation? place,
  }) =>
      GoodsPaper(
        place: place,
        kind: GoodsPaperKind.purchase,
        no: purchase.seriesNo,
        prefix: purchase.seriesPrefix,
        at: purchase.purchasedAt,
        supplierName: purchase.supplierName,
        supplierIsCash: purchase.supplierIsCash,
        supplierPhone: supplier?.phone,
        supplierAddress: supplier?.address,
        supplierDocNo: purchase.supplierDocNo,
        supplierDocAt: purchase.supplierDocAt,
        userName: purchase.userName,
        currencyCode: purchase.currencyCode,
        prices: prices,
        lines: [
          for (final item in purchase.items)
            GoodsPaperLine(
              name: item.name,
              code: item.code,
              unitName: item.unitName,
              qtyThousandths: item.qtyThousandths,
              freeThousandths: item.freeThousandths,
              packageFactorThousandths: item.packageFactorThousandths,
              baseUnitName: item.baseUnitName,
              unitPriceMinor: item.unitPriceMinor,
              totalMinor: item.totalMinor,
            ),
        ],
        subtotalMinor: purchase.subtotalMinor,
        discountMinor: purchase.discountMinor,
        transportMinor:
            purchase.transportElsewhere ? 0 : purchase.transportMinor,
        taxMinor: purchase.taxMinor,
        totalMinor: purchase.totalMinor,
        paidMinor: purchase.paidMinor,
        note: purchase.note,
        voided: purchase.isVoided,
      );

  factory GoodsPaper.goodsBack(
    PurchaseReturn document, {
    required bool prices,
    Supplier? supplier,
    StockLocation? place,
  }) =>
      GoodsPaper(
        place: place,
        kind: GoodsPaperKind.goodsBack,
        no: document.seriesNo,
        prefix: document.seriesPrefix,
        ofNo: document.purchaseSeriesNo,
        ofPrefix: document.purchasePrefix,
        at: document.returnedAt,
        supplierName: document.supplierName,
        supplierIsCash: document.supplierIsCash,
        supplierPhone: supplier?.phone,
        supplierAddress: supplier?.address,
        userName: document.userName,
        currencyCode: document.currencyCode,
        prices: prices,
        lines: [
          for (final item in document.items)
            GoodsPaperLine(
              name: item.name,
              unitName: item.unitName,
              qtyThousandths: item.qtyThousandths,
              totalMinor: item.totalMinor,
            ),
        ],
        totalMinor: document.totalMinor,
        paidMinor: document.cashMinor,
        method: document.refundMethod,
        note: document.reason,
      );

  /// AN ORDER (app 2.0.6): what the shop asks for. Prices only when the shop
  /// put them on it, and only for whoever may see them.
  factory GoodsPaper.order(
    PurchaseOrder order, {
    required bool prices,
    Supplier? supplier,
  }) =>
      GoodsPaper(
        kind: GoodsPaperKind.order,
        no: order.seriesNo,
        prefix: order.seriesPrefix,
        at: order.orderedAt,
        supplierName: order.supplierName,
        supplierIsCash: false,
        supplierPhone: supplier?.phone ?? order.supplierPhone,
        supplierAddress: supplier?.address,
        userName: order.userName,
        currencyCode: order.currencyCode ?? '',
        prices: prices && order.currencyCode != null,
        lines: [
          for (final item in order.items)
            GoodsPaperLine(
              name: item.name,
              code: item.code,
              unitName: item.unitName,
              qtyThousandths: item.qtyThousandths,
              packageFactorThousandths: item.packageFactorThousandths,
              baseUnitName: item.baseUnitName,
              unitPriceMinor: item.unitPriceMinor,
              totalMinor: item.totalMinor,
            ),
        ],
        subtotalMinor: order.totalMinor ?? 0,
        totalMinor: order.totalMinor ?? 0,
        note: order.note,
        voided: order.state == OrderState.cancelled ||
            order.state == OrderState.restCancelled,
      );

  bool get isBack => kind == GoodsPaperKind.goodsBack;

  String title(AppLocalizations l10n) => switch (kind) {
        GoodsPaperKind.purchase => l10n.purPaperPurchase,
        GoodsPaperKind.goodsBack => l10n.purPaperReturn,
        GoodsPaperKind.order => l10n.ordPaperTitle,
      };

  /// What the last line adds up to: an order only guesses.
  String totalLabel(AppLocalizations l10n) => kind == GoodsPaperKind.order
      ? l10n.ordPaperTotal
      : l10n.totalLabel;

  String supplier(AppLocalizations l10n) =>
      supplierIsCash ? l10n.purCashSupplier : supplierName.trim();

  String number(AppLocalizations l10n, String shownNo) {
    final text = documentNumber(shownNo, prefix);
    return switch (kind) {
      GoodsPaperKind.purchase => l10n.purPaperPurchaseNo(text),
      GoodsPaperKind.goodsBack => l10n.purPaperReturnNo(text),
      GoodsPaperKind.order => l10n.ordPaperNo(text),
    };
  }

  String? from(AppLocalizations l10n, String Function(int no) shown) =>
      ofNo == null
          ? null
          : l10n.purPaperFromPurchase(documentNumber(shown(ofNo!), ofPrefix));
}

enum GoodsPaperKind { purchase, goodsBack, order }

class GoodsPaperLine {
  const GoodsPaperLine({
    required this.name,
    this.code,
    this.unitName,
    required this.qtyThousandths,
    this.freeThousandths = 0,
    this.packageFactorThousandths,
    this.baseUnitName,
    this.unitPriceMinor,
    this.totalMinor,
  });

  final String name;
  final String? code;
  final String? unitName;
  final int qtyThousandths;
  final int freeThousandths;
  final int? packageFactorThousandths;
  final String? baseUnitName;
  final int? unitPriceMinor;

  /// Null = the price is missing.
  final int? totalMinor;

  /// "10 carton".
  String quantity(String language, {int? thousandths}) {
    final qty = formatQuantity(
      thousandths ?? qtyThousandths,
      locale: language,
    );
    final unit = unitName?.trim() ?? '';
    return unit.isEmpty ? qty : '$qty $unit';
  }

  /// The name with what came for nothing: "Rice (+ 1 carton free)".
  String shownName(AppLocalizations l10n, String language) =>
      freeThousandths <= 0
          ? name
          : '$name (${l10n.purPaperFree(quantity(language, thousandths: freeThousandths))})';
}

/// A payment to a supplier (or money a supplier gave back).
class SupplierReceiptData {
  const SupplierReceiptData({
    required this.entry,
    required this.supplier,
    this.beforeMinor,
    this.afterMinor,
  });

  final SupplierEntry entry;
  final Supplier supplier;

  /// What the shop owed them in this currency, before it and after it; null
  /// = not said (a cash purchase has no account).
  final int? beforeMinor;
  final int? afterMinor;
}

/// A supplier's account over a period.
class SupplierStatementData {
  const SupplierStatementData({
    required this.statement,
    required this.printedAt,
  });

  final SupplierStatement statement;
  final DateTime printedAt;

  Supplier get supplier => statement.supplier;
}

/// "Until 12/20", "the whole account", or null = two dates.
String? _periodWords(
  AppLocalizations l10n,
  SupplierStatement statement,
  String Function(DateTime day) day,
) {
  final last = statement.to?.toLocal().subtract(const Duration(days: 1));
  if (statement.from != null) return null;
  return last == null
      ? l10n.statementWholeAccount
      : l10n.statementUntil(day(last));
}

DateTime _lastDay(SupplierStatementData data) =>
    data.statement.to?.toLocal().subtract(const Duration(days: 1)) ??
    data.printedAt;

// ---- The receipt strip -------------------------------------------------------------

InvoiceMoney _moneyOf(InvoiceSettings s, Map<String, Currency> currencies) =>
    InvoiceMoney(
      currencies: currencies,
      display: s.currencyDisplay,
      locale: s.language,
    );

/// A purchase, or goods back, as it is printed and shared.
class GoodsPaperView extends StatelessWidget {
  const GoodsPaperView({
    super.key,
    required this.paper,
    required this.settings,
    required this.currencies,
    this.logo,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.isCopy = false,
  });

  final GoodsPaper paper;
  final InvoiceSettings settings;
  final Map<String, Currency> currencies;
  final ui.Image? logo;
  final EdgeInsets padding;
  final bool isCopy;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final p = paper;
    final code = p.currencyCode;
    final money = _moneyOf(s, currencies);
    final words = lookupAppLocalizations(Locale(s.language));
    final user = printedCashierName(s, p.userName);
    final phone = p.supplierPhone?.trim() ?? '';
    final docNo = p.supplierDocNo?.trim() ?? '';
    final note = p.note?.trim() ?? '';

    final rest = p.totalMinor - p.paidMinor;
    return PaperFrame(
      settings: s,
      logo: logo,
      padding: padding,
      isCopy: isCopy,
      cancelled: p.voided,
      title: p.title(words),
      builder: (style) {
        final l10n = style.l10n;
        final gap = style.gap;
        Widget pair(String label, Widget value) =>
            PaperPair(label: label, gap: gap, value: value);
        Widget amount(String label, int minor) => PaperPair(
              label: label,
              gap: gap,
              colon: false,
              value: Text(money.amount(minor, code)),
            );
        return [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: gap,
            children: [
              Text(
                p.number(l10n, localizeDigits('${p.no}', s.language)),
                style: style.bold,
              ),
              Text(
                formatInvoiceDateTime(p.at, locale: s.language),
                textDirection: TextDirection.ltr,
              ),
            ],
          ),
          if (p.from(l10n, (no) => localizeDigits('$no', s.language))
              case final from?)
            Text(from),
          if (user.isNotEmpty) pair(l10n.deviceCashierLabel, Text(user)),

          style.rule,
          pair(
            l10n.purPaperSupplier,
            Text(p.supplier(l10n), style: style.bold),
          ),
          if (phone.isNotEmpty)
            pair(
              l10n.invoicePhoneLabel,
              Text(phone, textDirection: TextDirection.ltr),
            ),
          if (docNo.isNotEmpty)
            pair(
              l10n.purDocNo,
              Text(docNo, textDirection: TextDirection.ltr),
            ),
          if (p.supplierDocAt case final day?)
            pair(
              l10n.purDocDay,
              Text(
                formatInvoiceDate(day.toLocal(), locale: s.language),
                textDirection: TextDirection.ltr,
              ),
            ),
          if (p.place case final place?)
            pair(
              l10n.purPlace,
              Text(
                placeName(l10n, place),
                key: const ValueKey('goods-paper-place'),
              ),
            ),
          style.rule,
          if (p.prices && s.itemsLayout == InvoiceItemsLayout.table) ...[
            InvoiceItemsTable(
              rows: [
                for (final line in p.lines)
                  ItemsTableRow(
                    name: line.shownName(l10n, s.language),
                    code: line.code,
                    text: InvoiceLineText(
                      quantity: line.quantity(s.language),
                      unitPrice: p.isBack
                          ? null
                          : line.unitPriceMinor == null
                              ? '—'
                              : money.amount(
                                  line.unitPriceMinor!,
                                  code,
                                  withCurrency: false,
                                ),
                      total: line.totalMinor == null
                          ? '—'
                          : money.amount(
                              line.totalMinor!,
                              code,
                              withCurrency: false,
                            ),
                      isCrossCurrency: false,
                    ),
                  ),
              ],
              headers: ItemsTableHeaders(
                item: l10n.invoiceTableItem,
                qty: l10n.invoiceTableQty,
                price: l10n.invoiceTablePrice,
                total: l10n.a4ColTotal,
              ),
              showCode: s.showItemCode,
              showPrice: !p.isBack,
              base: style.base,
              body: style.body,
              bold: style.bold,
            ),
            SizedBox(
              height: switch (style.rule) {
                final PaperRule rule => rule.height,
                _ => style.gap,
              },
            ),
          ] else ...[
            for (final line in p.lines)
              _GoodsLine(
                line: line,
                paper: p,
                style: style,
                money: money,
                showCode: s.showItemCode,
                language: s.language,
              ),
            style.rule,
          ],
          if (p.prices) ...[
            if (p.discountMinor > 0 ||
                p.transportMinor > 0 ||
                p.taxMinor > 0)
              amount(l10n.subtotalLabel, p.subtotalMinor),
            if (p.discountMinor > 0) amount(l10n.purDiscount, p.discountMinor),
            if (p.transportMinor > 0)
              amount(l10n.purTransport, p.transportMinor),
            if (p.taxMinor > 0) amount(l10n.purTax, p.taxMinor),
            PaperPair(
              label: p.totalLabel(l10n),
              gap: gap,
              colon: false,
              labelStyle: style.bold.copyWith(fontSize: style.base * 1.3),
              value: Text(
                money.amount(p.totalMinor, code),
                style: style.bold.copyWith(fontSize: style.base * 1.3),
              ),
            ),
            if (p.paidMinor > 0 && !p.voided) ...[
              amount(
                p.isBack ? l10n.purPaperCashBack : l10n.invoicePaidLabel,
                p.paidMinor,
              ),
              if (rest > 0)
                amount(
                  p.isBack ? l10n.purPaperOffDebt : l10n.purPaperRest,
                  rest,
                ),
            ],
          ],
          if (note.isNotEmpty) ...[
            SizedBox(height: gap * 0.5),
            pair(
              p.isBack ? l10n.reasonLabel : l10n.receiptNoteLabel,
              Text(note),
            ),
          ],
        ];
      },
    );
  }
}

/// One line of goods in the list layout — and the only layout of a paper
/// without prices: the name, then how many and what it costs.
class _GoodsLine extends StatelessWidget {
  const _GoodsLine({
    required this.line,
    required this.paper,
    required this.style,
    required this.money,
    required this.showCode,
    required this.language,
  });

  final GoodsPaperLine line;
  final GoodsPaper paper;
  final PaperStyle style;
  final InvoiceMoney money;
  final bool showCode;
  final String language;

  @override
  Widget build(BuildContext context) {
    final gap = style.gap;
    final code = line.code;
    final price = paper.prices ? line.unitPriceMinor : null;
    final total = line.totalMinor;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: gap * 0.25),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (showCode && code != null && code.isNotEmpty) ...[
                Text(code, textDirection: TextDirection.ltr),
                SizedBox(width: gap),
              ],
              Expanded(
                child: Text(
                  line.shownName(style.l10n, language),
                  style: style.bold,
                ),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: gap,
            children: [
              Wrap(
                spacing: gap * 0.6,
                children: [
                  Text(line.quantity(language)),
                  if (price != null) ...[
                    const Text('×'),
                    Text(
                      money.amount(
                        price,
                        paper.currencyCode,
                        withCurrency: false,
                      ),
                    ),
                  ],
                ],
              ),
              if (paper.prices)
                Text(
                  total == null
                      ? '—'
                      : money.amount(
                          total,
                          paper.currencyCode,
                          withCurrency: false,
                        ),
                  style: style.bold,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A PAYMENT VOUCHER ("سند صرف"): who was paid, how much of the debt it
/// pays, what was handed over, and the balance before and after.
class SupplierReceiptView extends StatelessWidget {
  const SupplierReceiptView({
    super.key,
    required this.data,
    required this.settings,
    required this.currencies,
    this.logo,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.isCopy = false,
  });

  final SupplierReceiptData data;
  final InvoiceSettings settings;
  final Map<String, Currency> currencies;
  final ui.Image? logo;
  final EdgeInsets padding;
  final bool isCopy;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final entry = data.entry;
    final code = entry.currencyCode;
    final money = _moneyOf(s, currencies);
    final words = lookupAppLocalizations(Locale(s.language));
    final user = printedCashierName(s, entry.userName);
    final phone = data.supplier.phone?.trim() ?? '';
    final note = entry.note?.trim() ?? '';
    return PaperFrame(
      settings: s,
      logo: logo,
      padding: padding,
      isCopy: isCopy,
      cancelled: entry.reversed,
      title: _receiptTitle(words, entry),
      builder: (style) {
        final l10n = style.l10n;
        final gap = style.gap;
        Widget balance(String label, int minor, {TextStyle? textStyle}) =>
            PaperPair(
              label: label,
              gap: gap,
              colon: false,
              labelStyle: textStyle,
              value: PaperBalance(
                baseMinor: -minor,
                money: money,
                currencyCode: code,
                l10n: l10n,
                gap: gap,
                style: textStyle,
              ),
            );
        return [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: gap,
            children: [
              if (entry.receiptSeriesNo != null)
                Text(
                  l10n.purPaperVoucherNo(
                    documentNumber(
                      localizeDigits('${entry.receiptSeriesNo}', s.language),
                      entry.seriesPrefix,
                    ),
                  ),
                  style: style.bold,
                ),
              Text(
                formatInvoiceDateTime(entry.datedAt, locale: s.language),
                textDirection: TextDirection.ltr,
              ),
            ],
          ),
          if (user.isNotEmpty)
            PaperPair(
              label: l10n.deviceCashierLabel,
              gap: gap,
              value: Text(user),
            ),
          style.rule,
          PaperPair(
            label: _receiptWhom(l10n, entry),
            gap: gap,
            value: Text(supplierName(l10n, data.supplier), style: style.bold),
          ),
          if (phone.isNotEmpty)
            PaperPair(
              label: l10n.invoicePhoneLabel,
              gap: gap,
              value: Text(phone, textDirection: TextDirection.ltr),
            ),
          style.rule,
          if (data.beforeMinor case final before?)
            balance(l10n.previousBalanceLabel, before),
          PaperPair(
            label: l10n.amountLabel,
            gap: gap,
            colon: false,
            labelStyle: style.bold.copyWith(fontSize: style.base * 1.2),
            value: Text(
              money.amount(entry.amountMinor, code),
              style: style.bold.copyWith(fontSize: style.base * 1.2),
            ),
          ),
          if (entry.paidMinor case final paid?)
            if (entry.paidCurrencyCode case final paidCode?)
              PaperPair(
                label: l10n.purPaperPaidAs,
                gap: gap,
                value: Text(money.amount(paid, paidCode)),
              ),
          if (entry.method case final method?)
            PaperPair(
              label: l10n.receiptMethodLabel,
              gap: gap,
              value: Text(paymentMethodLabel(l10n, method)),
            ),
          if (data.afterMinor case final after?)
            balance(l10n.newBalanceLabel, after, textStyle: style.bold),
          if (note.isNotEmpty) ...[
            SizedBox(height: gap * 0.5),
            PaperPair(
              label: l10n.receiptNoteLabel,
              gap: gap,
              value: Text(note),
            ),
          ],
        ];
      },
    );
  }
}

String _receiptTitle(AppLocalizations l10n, SupplierEntry entry) =>
    entry.type == SupplierEntryType.refund
        ? l10n.purEntryRefund
        : l10n.purPaperVoucher;

String _receiptWhom(AppLocalizations l10n, SupplierEntry entry) =>
    entry.type == SupplierEntryType.refund
        ? l10n.receiptReceivedFrom
        : l10n.purPaperPaidTo;

/// The supplier's statement: for each currency what was owed before, every
/// entry with the balance after it, and what is owed at the end.
class SupplierStatementView extends StatelessWidget {
  const SupplierStatementView({
    super.key,
    required this.data,
    required this.settings,
    required this.currencies,
    this.logo,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.isCopy = false,
  });

  final SupplierStatementData data;
  final InvoiceSettings settings;
  final Map<String, Currency> currencies;
  final ui.Image? logo;
  final EdgeInsets padding;
  final bool isCopy;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final money = _moneyOf(s, currencies);
    final phone = data.supplier.phone?.trim() ?? '';
    final parts = data.statement.parts;
    return PaperFrame(
      settings: s,
      logo: logo,
      padding: padding,
      isCopy: isCopy,
      title: lookupAppLocalizations(Locale(s.language)).purPaperStatement,
      builder: (style) {
        final l10n = style.l10n;
        final gap = style.gap;
        String day(DateTime at) =>
            formatInvoiceDate(at.toLocal(), locale: s.language);
        final period = _periodWords(l10n, data.statement, day);
        Widget balance(int minor, String code, {TextStyle? textStyle}) =>
            PaperBalance(
              baseMinor: -minor,
              money: money,
              currencyCode: code,
              l10n: l10n,
              gap: gap,
              style: textStyle,
            );
        return [
          PaperPair(
            label: l10n.purPaperSupplier,
            gap: gap,
            value: Text(supplierName(l10n, data.supplier), style: style.bold),
          ),
          if (phone.isNotEmpty)
            PaperPair(
              label: l10n.invoicePhoneLabel,
              gap: gap,
              value: Text(phone, textDirection: TextDirection.ltr),
            ),
          if (period != null)
            Text(period, textAlign: TextAlign.center)
          else
            PaperAtoms(
              gap: gap * 0.6,
              children: [
                Text(
                  day(data.statement.from!),
                  textDirection: TextDirection.ltr,
                ),
                const Text('—'),
                Text(day(_lastDay(data)), textDirection: TextDirection.ltr),
              ],
            ),
          if (parts.isEmpty) ...[
            style.rule,
            Text(l10n.statementNoEntries, textAlign: TextAlign.center),
          ],
          for (final part in parts) ...[
            style.rule,
            if (parts.length > 1)
              Text(
                money.label(part.currencyCode),
                textAlign: TextAlign.center,
                style: style.bold,
              ),
            PaperPair(
              label: l10n.statementOpening,
              gap: gap,
              colon: false,
              value: balance(part.openingMinor, part.currencyCode),
            ),
            style.rule,
            if (part.entries.isEmpty)
              Text(l10n.statementNoEntries, textAlign: TextAlign.center),
            for (final entry in part.entries)
              _StatementEntry(
                entry: entry,
                style: style,
                money: money,
                language: s.language,
              ),
            style.rule,
            PaperPair(
              label: l10n.statementClosing,
              gap: gap,
              colon: false,
              labelStyle: style.bold.copyWith(fontSize: style.base * 1.15),
              value: balance(
                part.closingMinor,
                part.currencyCode,
                textStyle: style.bold.copyWith(fontSize: style.base * 1.15),
              ),
            ),
          ],
          SizedBox(height: gap * 0.5),
          Text(
            formatInvoiceDateTime(data.printedAt, locale: s.language),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: style.small,
          ),
        ];
      },
    );
  }
}

String _entryWords(
  AppLocalizations l10n,
  SupplierEntry entry,
  String language,
) {
  final text = supplierEntryText(l10n, entry, locale: language);
  return entry.reversed ? '$text (${l10n.entryReversed})' : text;
}

class _StatementEntry extends StatelessWidget {
  const _StatementEntry({
    required this.entry,
    required this.style,
    required this.money,
    required this.language,
  });

  final SupplierEntry entry;
  final PaperStyle style;
  final InvoiceMoney money;
  final String language;

  @override
  Widget build(BuildContext context) {
    final l10n = style.l10n;
    final gap = style.gap;
    final code = entry.currencyCode;
    final after = entry.balanceAfterMinor ?? 0;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: gap * 0.25),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: gap,
            children: [
              Text(
                formatInvoiceDate(entry.datedAt.toLocal(), locale: language),
                textDirection: TextDirection.ltr,
              ),
              Text(_entryWords(l10n, entry, language), style: style.bold),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: gap,
            children: [
              Wrap(
                spacing: gap * 0.6,
                children: [
                  Text(
                    entry.direction > 0 ? l10n.ledgerCredit : l10n.ledgerDebit,
                  ),
                  Text(
                    money.amount(entry.amountMinor, code, withCurrency: false),
                  ),
                ],
              ),
              Wrap(
                spacing: gap * 0.6,
                children: [
                  if (after != 0)
                    Text(after > 0 ? l10n.paperCredit : l10n.paperOwes),
                  Text(
                    money.amount(after.abs(), code, withCurrency: false),
                    style: style.bold,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- A4 ------------------------------------------------------------------------------

List<A4Field> _a4Meta(A4Kit kit, DateTime at, String? userName) => [
      A4Field(kit.l10n.dateLabel, kit.dateTime(at)),
      if (printedCashierName(kit.s, userName).isNotEmpty)
        A4Field(
          kit.l10n.deviceCashierLabel,
          printedCashierName(kit.s, userName),
        ),
    ];

List<A4Field> _a4Party(
  A4Kit kit, {
  required String label,
  required String name,
  String? phone,
  String? address,
}) =>
    [
      A4Field(label, name, bold: true),
      if ((phone ?? '').trim().isNotEmpty)
        A4Field(kit.l10n.invoicePhoneLabel, phone!.trim()),
      if ((address ?? '').trim().isNotEmpty)
        A4Field(kit.l10n.a4AddressLabel, address!.trim()),
    ];

pw.Document buildA4Goods(
  GoodsPaper paper, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final s = kit.s;
  final l10n = kit.l10n;
  final p = paper;
  final code = p.currencyCode;
  final rest = p.totalMinor - p.paidMinor;
  pw.Widget amount(int? minor, {bool bold = false}) => minor == null
      ? kit.cellText('—', align: A4Align.end)
      : kit.cell(
          kit.amount(minor, code, withCurrency: false, size: 9, bold: bold),
        );

  final columns = [
    A4Column(l10n.a4ColNo, fixed: 24, align: A4Align.center),
    A4Column(l10n.a4ColItem, flex: 5),
    A4Column(l10n.a4ColUnit, flex: 1.9),
    A4Column(l10n.a4ColQty, flex: 1.4, align: A4Align.end),
    if (p.prices && !p.isBack)
      A4Column(l10n.a4ColUnitPrice, flex: 2.3, align: A4Align.end),
    if (p.prices) A4Column(l10n.a4ColTotal, flex: 2.5, align: A4Align.end),
  ];
  final rows = [
    for (final (index, line) in p.lines.indexed)
      [
        kit.cellText(kit.digits(index + 1), align: A4Align.center),
        kit.cell(
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              kit.text(line.shownName(l10n, kit.language), size: 9),
              if (s.showItemCode && (line.code ?? '').isNotEmpty)
                kit.text(line.code!, size: 7.5),
            ],
          ),
        ),
        kit.cell(
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              kit.text(line.unitName?.trim() ?? '', size: 9),
              if (line.packageFactorThousandths case final factor?)
                kit.atoms(
                  [
                    kit.atom('×', size: 7.5),
                    kit.atom(
                      formatQuantity(factor, locale: kit.language),
                      size: 7.5,
                    ),
                    if ((line.baseUnitName ?? '').trim().isNotEmpty)
                      kit.atom(line.baseUnitName!.trim(), size: 7.5),
                  ],
                  gap: 2,
                ),
            ],
          ),
        ),
        kit.cellText(
          formatQuantity(line.qtyThousandths, locale: kit.language),
          align: A4Align.end,
        ),
        if (p.prices && !p.isBack) amount(line.unitPriceMinor),
        if (p.prices) amount(line.totalMinor, bold: true),
      ],
  ];
  pw.Widget pair(String label, int minor) =>
      kit.pair(label, kit.amount(minor, code));
  final docNo = p.supplierDocNo?.trim() ?? '';
  return buildA4Document(
    kit,
    heading: p.number(l10n, kit.digits(p.no)),
    subheading: p.from(l10n, kit.digits),
    meta: [
      ..._a4Meta(kit, p.at, p.userName),
      if (docNo.isNotEmpty) A4Field(l10n.purDocNo, docNo),
      if (p.supplierDocAt case final day?)
        A4Field(l10n.purDocDay, kit.date(day)),
      if (p.place case final place?)
        A4Field(l10n.purPlace, placeName(l10n, place)),
    ],
    party: _a4Party(
      kit,
      label: l10n.purPaperSupplier,
      name: p.supplier(l10n),
      phone: p.supplierPhone,
      address: p.supplierAddress,
    ),
    copy: copy,
    cancelled: p.voided,
    body: [kit.table(columns, rows)],
    notesTitle: p.isBack ? l10n.reasonLabel : l10n.receiptNoteLabel,
    notes: [p.note ?? ''],
    totals: [
      if (p.prices) ...[
        if (p.discountMinor > 0 || p.transportMinor > 0 || p.taxMinor > 0)
          pair(l10n.subtotalLabel, p.subtotalMinor),
        if (p.discountMinor > 0) pair(l10n.purDiscount, p.discountMinor),
        if (p.transportMinor > 0) pair(l10n.purTransport, p.transportMinor),
        if (p.taxMinor > 0) pair(l10n.purTax, p.taxMinor),
        kit.pair(
          p.totalLabel(l10n),
          kit.amount(p.totalMinor, code, size: 12.5, bold: true),
          bold: true,
          size: 12.5,
        ),
        if (p.paidMinor > 0 && !p.voided) ...[
          pair(
            p.isBack ? l10n.purPaperCashBack : l10n.invoicePaidLabel,
            p.paidMinor,
          ),
          if (rest > 0)
            pair(
              p.isBack ? l10n.purPaperOffDebt : l10n.purPaperRest,
              rest,
            ),
        ],
      ],
    ],
  );
}

pw.Document buildA4SupplierReceipt(
  SupplierReceiptData data, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final l10n = kit.l10n;
  final entry = data.entry;
  final code = entry.currencyCode;
  return buildA4Document(
    kit,
    heading: entry.receiptSeriesNo == null
        ? _receiptTitle(l10n, entry)
        : l10n.purPaperVoucherNo(
            documentNumber(
              kit.digits(entry.receiptSeriesNo!),
              entry.seriesPrefix,
            ),
          ),
    meta: _a4Meta(kit, entry.datedAt, entry.userName),
    party: _a4Party(
      kit,
      label: _receiptWhom(l10n, entry),
      name: supplierName(l10n, data.supplier),
      phone: data.supplier.phone,
      address: data.supplier.address,
    ),
    copy: copy,
    cancelled: entry.reversed,
    totalsWidth: 290,
    notesTitle: l10n.receiptNoteLabel,
    notes: [entry.note ?? ''],
    totals: [
      if (data.beforeMinor case final before?)
        kit.pair(l10n.previousBalanceLabel, kit.balance(-before, code)),
      kit.pair(
        l10n.amountLabel,
        kit.amount(entry.amountMinor, code, size: 12.5, bold: true),
        bold: true,
        size: 12.5,
      ),
      if (entry.paidMinor case final paid?)
        if (entry.paidCurrencyCode case final paidCode?)
          kit.pair(l10n.purPaperPaidAs, kit.amount(paid, paidCode)),
      if (entry.method case final method?)
        kit.pair(
          l10n.receiptMethodLabel,
          kit.text(paymentMethodLabel(l10n, method)),
        ),
      if (data.afterMinor case final after?) ...[
        kit.rule(space: 2),
        kit.pair(
          l10n.newBalanceLabel,
          kit.balance(-after, code, bold: true),
          bold: true,
        ),
      ],
    ],
  );
}

pw.Document buildA4SupplierStatement(
  SupplierStatementData data, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final l10n = kit.l10n;
  final parts = data.statement.parts;
  var period = _periodWords(l10n, data.statement, kit.date);
  if (period == null) {
    final first = kit.date(data.statement.from!);
    final last = kit.date(_lastDay(data));
    // As on the customer's statement: the first date where reading starts.
    period = kit.rtl ? '$last — $first' : '$first — $last';
  }
  final empty = kit.cellText('');
  final columns = [
    A4Column(l10n.dateLabel, flex: 1.9),
    A4Column(l10n.a4ColDescription, flex: 4.2),
    A4Column(l10n.ledgerDebit, flex: 2.2, align: A4Align.end),
    A4Column(l10n.ledgerCredit, flex: 2.2, align: A4Align.end),
    A4Column(l10n.balanceLabel, flex: 2.7, align: A4Align.end),
  ];
  List<List<pw.Widget>> rows(SupplierStatementPart part) {
    final code = part.currencyCode;
    pw.Widget money(int minor) => kit.cell(
          kit.amount(minor, code, withCurrency: false, size: 9),
        );
    pw.Widget running(int minor, {bool bold = false}) => kit.cell(
          kit.balance(-minor, code, withCurrency: false, size: 9, bold: bold),
        );
    return [
      [
        empty,
        kit.cellText(l10n.statementOpening, bold: true),
        empty,
        empty,
        running(part.openingMinor, bold: true),
      ],
      for (final entry in part.entries)
        [
          kit.cellText(kit.date(entry.datedAt)),
          kit.cellText(_entryWords(l10n, entry, kit.language)),
          entry.direction > 0 ? empty : money(entry.amountMinor),
          entry.direction > 0 ? money(entry.amountMinor) : empty,
          running(entry.balanceAfterMinor ?? 0),
        ],
      [
        empty,
        kit.cellText(l10n.statementClosing, bold: true),
        empty,
        empty,
        running(part.closingMinor, bold: true),
      ],
    ];
  }

  return buildA4Document(
    kit,
    heading: l10n.purPaperStatement,
    meta: [
      A4Field(l10n.a4PeriodLabel, period),
      A4Field(l10n.a4PrintedOnLabel, kit.dateTime(data.printedAt)),
    ],
    party: _a4Party(
      kit,
      label: l10n.purPaperSupplier,
      name: supplierName(l10n, data.supplier),
      phone: data.supplier.phone,
      address: data.supplier.address,
    ),
    copy: copy,
    body: [
      for (final (index, part) in parts.indexed) ...[
        if (index > 0) pw.SizedBox(height: 12),
        if (parts.length > 1) kit.heading(kit.money.label(part.currencyCode)),
        kit.table(columns, rows(part), shadedLast: 1),
      ],
      if (parts.isEmpty)
        kit.aligned(kit.text(l10n.statementNoEntries), A4Align.center),
    ],
    totals: [
      for (final part in parts)
        kit.pair(
          l10n.statementClosing,
          kit.balance(
            -part.closingMinor,
            part.currencyCode,
            size: 11.5,
            bold: true,
          ),
          bold: true,
          size: 11.5,
        ),
    ],
  );
}

// ---- As papers for the output pipeline ---------------------------------------------

const _strip = EdgeInsets.symmetric(vertical: 8);

LedgerPaper goodsPaper(GoodsPaper paper) => LedgerPaper(
      kind: DocumentKind.purchase,
      a4: (context, {required copy}) =>
          buildA4Goods(paper, context: context, copy: copy),
      fileName: '${switch (paper.kind) {
        GoodsPaperKind.purchase => 'purchase',
        GoodsPaperKind.goodsBack => 'purchase-return',
        GoodsPaperKind.order => 'order',
      }}-${documentFileNumber(paper.no, paper.prefix)}',
      caption: (l10n) =>
          '${paper.number(l10n, '${paper.no}')} — ${paper.supplier(l10n)}',
      customerPhone: paper.supplierPhone,
      build: (c, {padding, required copy}) => GoodsPaperView(
        paper: paper,
        settings: c.settings,
        currencies: c.currencies,
        logo: c.logo,
        isCopy: copy,
        padding: padding ?? _strip,
      ),
    );

LedgerPaper supplierReceiptPaper(SupplierReceiptData data) => LedgerPaper(
      kind: DocumentKind.purchase,
      a4: (context, {required copy}) =>
          buildA4SupplierReceipt(data, context: context, copy: copy),
      fileName: 'supplier-payment-${documentFileNumber(
        data.entry.receiptSeriesNo ?? data.entry.id,
        data.entry.seriesPrefix,
      )}',
      caption: (l10n) => data.entry.receiptSeriesNo == null
          ? '${_receiptTitle(l10n, data.entry)} — '
              '${supplierName(l10n, data.supplier)}'
          : l10n.purPaperVoucherNo(
              documentNumber(
                '${data.entry.receiptSeriesNo}',
                data.entry.seriesPrefix,
              ),
            ),
      customerPhone: data.supplier.phone,
      build: (c, {padding, required copy}) => SupplierReceiptView(
        data: data,
        settings: c.settings,
        currencies: c.currencies,
        logo: c.logo,
        isCopy: copy,
        padding: padding ?? _strip,
      ),
    );

LedgerPaper supplierStatementPaper(SupplierStatementData data) {
  final at = data.printedAt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return LedgerPaper(
    kind: DocumentKind.purchase,
    a4: (context, {required copy}) =>
        buildA4SupplierStatement(data, context: context, copy: copy),
    fileName: 'supplier-statement-${data.supplier.id}-'
        '${at.year}${two(at.month)}${two(at.day)}',
    caption: (l10n) =>
        '${l10n.purPaperStatement} — ${supplierName(l10n, data.supplier)}',
    customerPhone: data.supplier.phone,
    build: (c, {padding, required copy}) => SupplierStatementView(
      data: data,
      settings: c.settings,
      currencies: c.currencies,
      logo: c.logo,
      isCopy: copy,
      padding: padding ?? _strip,
    ),
  );
}
