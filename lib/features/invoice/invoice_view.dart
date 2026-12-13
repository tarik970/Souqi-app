import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

import 'cashier_line.dart';
import '../../core/format/document_number.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/voucher_format.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_extras.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import 'contact_lines.dart';
import 'invoice_items_table.dart';
import 'invoice_text.dart';
import 'payment_qr.dart';
import '../../core/text/app_fonts.dart';
import 'legal_text.dart';
import '../../domain/models/legal_settings.dart';

const _ink = Color(0xFF000000);
const _paper = Color(0xFFFFFFFF);

/// The invoice as it is printed and shared — ONE widget for the thermal
/// print, the shared image/PDF, the settings preview and the on-screen view.
///
/// It is laid out with one logical pixel per printer dot, so the parent
/// gives it a width in dots (see [InvoiceSettings.printableDots]) and it
/// takes the height its content needs.
///
/// Self-contained on purpose: it sets its own direction (from the INVOICE
/// language, independent of the app language), its own font, colours and
/// strings, and ignores the phone's text-scale setting. It therefore renders
/// identically on screen and in the off-screen capture, which has no Theme,
/// no MediaQuery and no Localizations above it.
class InvoiceView extends StatelessWidget {
  const InvoiceView({
    super.key,
    required this.invoice,
    required this.settings,
    required this.currencies,
    this.logo,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.isCopy = false,
    this.codes = const [],
    this.itemsOnly = false,
  });

  final Invoice invoice;
  final InvoiceSettings settings;

  /// Draw only the sold items, in the chosen layout — the small preview
  /// under the "Items layout" setting. Same renderer, same widths.
  final bool itemsOnly;

  /// The prepaid card codes this invoice sold, printed under the totals:
  /// each in a large block with its product name and serial. The printer and
  /// share pipeline passes them in full — the customer is buying exactly
  /// these digits; the on-screen previews pass them with the secret dropped
  /// ([InvoiceCode.hidden]) and get the masked form.
  final List<InvoiceCode> codes;

  /// The currency table by code (symbols and decimal places).
  final Map<String, Currency> currencies;

  /// The decoded shop logo. Decoded by the caller so the first frame already
  /// contains it — the off-screen capture renders exactly one frame.
  final ui.Image? logo;

  /// White space around the content. The printer needs none at the sides
  /// (the paper margin is physical); a shared image gets some.
  final EdgeInsets padding;

  /// This is a REPRINT or a re-share from the archive, not the original
  /// receipt handed over at the till. It gets a "COPY / نسخة" mark at the
  /// top so nobody can present it as a second sale.
  final bool isCopy;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final l10n = lookupAppLocalizations(Locale(s.language));
    final money = InvoiceMoney(
      currencies: currencies,
      display: s.currencyDisplay,
      locale: s.language,
    );
    final base = s.baseFontSize.toDouble();
    final gap = base * 0.4;
    final body = TextStyle(
      fontFamily: fontFamilyFor(s.language),
      fontFamilyFallback: fontFallbackFor(s.language),
      fontSize: base,
      height: 1.3,
      color: _ink,
      // Medium, not Regular: thin strokes are the first thing a thermal head
      // loses.
      fontWeight: FontWeight.w500,
      decoration: TextDecoration.none,
    );
    final bold = body.copyWith(fontWeight: FontWeight.w700);
    final small = body.copyWith(fontSize: base * 0.8);
    final rule = PaperRule(thickness: base >= 28 ? 3 : 2, space: base * 0.4);

    final shopName = s.shopName.trim();
    final header = isolateSpacedNumbers(s.headerText.trim());
    final footer = isolateSpacedNumbers(s.footerText.trim());
    final customerName = invoice.customerName?.trim() ?? '';
    final customerPhone = invoice.customerPhone?.trim() ?? '';
    final accountNumber = invoice.accountNumber?.trim() ?? '';
    final accountProvider = invoice.accountProvider?.trim() ?? '';
    final rates = invoiceRatesUsed(invoice);
    // WHOLESALE: the price level the sale was made at — its name as it was
    // on the day, and only when the shop asked for it to be printed.
    final priceLevel = featureOn(Feature.priceLevels) && s.showPriceLevel
        ? invoice.priceLevelName?.trim() ?? ''
        : '';
    // USERS (app 1.3.0): who sold — the name stored on the invoice, and
    // only when the shop asked for it to be printed.
    final cashier = printedCashierName(s, invoice.cashierName);

    final meta = <Widget>[
      if (s.showInvoiceNumber || s.showDateTime)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: gap,
          children: [
            if (s.showInvoiceNumber)
              Text(
                l10n.invoiceNoLabel(
                  documentNumber(
                    localizeDigits('${invoice.seriesNo}', s.language),
                    invoice.seriesPrefix,
                  ),
                ),
                style: bold,
              ),
            if (s.showDateTime)
              Text(
                formatInvoiceDateTime(invoice.createdAt, locale: s.language),
                // A date is one left-to-right unit even on an Arabic invoice;
                // without this the bidi algorithm swaps the date and the time.
                textDirection: TextDirection.ltr,
              ),
          ],
        ),
      if (cashier.isNotEmpty)
        PaperPair(
          label: l10n.deviceCashierLabel,
          gap: gap,
          value: Text(cashier),
        ),
      if (priceLevel.isNotEmpty)
        PaperPair(
          label: l10n.invoicePriceLevelLabel,
          gap: gap,
          value: Text(priceLevel),
        ),
      if (featureOn(Feature.customers) && s.showCustomerName && customerName.isNotEmpty)
        PaperPair(label: l10n.invoiceCustomerLabel, gap: gap, value: Text(customerName)),
      if (featureOn(Feature.customers) && s.showCustomerPhone && customerPhone.isNotEmpty)
        PaperPair(
          label: l10n.invoicePhoneLabel,
          gap: gap,
          value: Text(customerPhone, textDirection: TextDirection.ltr),
        ),
      if (featureOn(Feature.accounts) && s.showAccountNumber && accountNumber.isNotEmpty)
        PaperPair(
          label: l10n.invoiceAccountLabel,
          gap: gap,
          // The provider and the number are separate text runs: the number
          // keeps its own left-to-right order, and a narrow paper wraps
          // between the two, never inside the number. The provider follows
          // the same toggle — it only says whose number this is.
          value: Wrap(
            alignment: WrapAlignment.end,
            spacing: gap * 0.6,
            children: [
              if (accountProvider.isNotEmpty) Text(accountProvider),
              Text(
                s.maskAccountNumber
                    ? maskAllButLast4(accountNumber)
                    : accountNumber,
                textDirection: TextDirection.ltr,
              ),
            ],
          ),
        ),
    ];

    final contacts = s.printedContacts;
    final contactsOnTop =
        contacts.isNotEmpty && s.contactsPosition == ContactsPosition.header;
    final contactsAtFoot =
        contacts.isNotEmpty && s.contactsPosition == ContactsPosition.footer;
    final contactLines = contacts.isEmpty
        ? null
        : PaperContactLines(contacts: contacts, language: s.language, gap: gap);
    // LEGAL & TAX (app 1.1.1): the document's title, the shop's tax
    // identity, the tax per rate and the legal footer line — each printed
    // only when the settings give it something to print.
    final title = legalText(s, LegalText.titleThermal, l10n);
    final identity = legalIdentityLines(s, l10n);
    final legalFooter = legalFooterLine(s, l10n);
    final tax = invoice.tax;
    final hasHeader = logo != null ||
        shopName.isNotEmpty ||
        header.isNotEmpty ||
        identity.isNotEmpty ||
        contactsOnTop;

    // THE ITEMS (the "Items layout" setting): the line texts once, then
    // either the table or the list every version before printed —
    // [_ItemBlock] by [_ItemBlock], exactly as before.
    final lines = [
      for (final item in invoice.items)
        describeInvoiceLine(
          item,
          invoiceCurrencyCode: invoice.currencyCode,
          money: money,
          showUnit: s.showUnit,
          showUnitPrice: s.showUnitPrice,
        ),
    ];
    final asTable = s.itemsLayout == InvoiceItemsLayout.table;
    final items = <Widget>[
      if (asTable)
        InvoiceItemsTable(
          rows: [
            for (var i = 0; i < invoice.items.length; i++)
              ItemsTableRow.ofItem(invoice.items[i], lines[i]),
          ],
          headers: ItemsTableHeaders(
            item: l10n.invoiceTableItem,
            qty: l10n.invoiceTableQty,
            price: l10n.invoiceTablePrice,
            total: l10n.invoiceTableTotal,
          ),
          showCode: s.showItemCode,
          showPrice: s.showUnitPrice,
          base: base,
          body: body,
          bold: bold,
        )
      else
        for (var i = 0; i < invoice.items.length; i++)
          _ItemBlock(
            item: invoice.items[i],
            text: lines[i],
            showCode: s.showItemCode,
            gap: gap,
            bold: bold,
          ),
    ];

    if (itemsOnly) {
      // The same frame as the whole paper below, around the items alone.
      return MediaQuery(
        data: const MediaQueryData(),
        child: Directionality(
          textDirection: s.isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: ColoredBox(
            color: _paper,
            child: DefaultTextStyle(
              style: body,
              child: Padding(
                padding: padding,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: items,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return MediaQuery(
      // Fresh data: no text scaling, no bold-text override from the phone.
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: s.isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: ColoredBox(
          color: _paper,
          child: DefaultTextStyle(
            style: body,
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A VOIDED invoice says so before anything else, on the
                  // screen, on every reprint and on every share: the paper
                  // is a record of a sale that no longer counts.
                  if (invoice.isVoided) ...[
                    PaperVoidMark(
                      label: l10n.invoiceVoidMark,
                      style: bold,
                      base: base,
                    ),
                    SizedBox(height: gap),
                  ],
                  // OUT OF AN ARCHIVE FILE (app 1.2.0): said above "COPY".
                  if (invoice.fromArchive) ...[
                    PaperCopyMark(
                      key: const ValueKey('paper-archive-mark'),
                      label: l10n.archiveFilePaperMark,
                      style: bold,
                      base: base,
                    ),
                    SizedBox(height: gap),
                  ],
                  if (isCopy) ...[
                    PaperCopyMark(label: l10n.invoiceCopyMark, style: bold, base: base),
                    SizedBox(height: gap),
                  ],
                  // DEMO MODE: a paper of the demo shop says so, at the top.
                  if (s.demoNotice) ...[
                    PaperCopyMark(
                      key: const ValueKey('paper-demo-mark'),
                      label: l10n.demoPaperMark,
                      style: bold,
                      base: base,
                    ),
                    SizedBox(height: gap),
                  ],
                  if (logo != null)
                    Padding(
                      padding: EdgeInsets.only(bottom: gap),
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: 0.45,
                          child: RawImage(
                            image: logo,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                    ),
                  if (shopName.isNotEmpty)
                    Text(
                      shopName,
                      textAlign: TextAlign.center,
                      style: bold.copyWith(fontSize: base * 1.45, height: 1.25),
                    ),
                  if (header.isNotEmpty)
                    Text(header, textAlign: TextAlign.center),
                  if (identity.isNotEmpty)
                    PaperIdentityLines(lines: identity, gap: gap, style: small),
                  if (contactsOnTop) contactLines!,
                  if (hasHeader) rule,
                  if (title.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(bottom: gap * 0.5),
                      child: Text(
                        title,
                        key: const ValueKey('invoice-doc-title'),
                        textAlign: TextAlign.center,
                        style: bold.copyWith(fontSize: base * 1.15),
                      ),
                    ),
                  ...meta,
                  if (invoice.isVoided)
                    PaperPair(
                      label: l10n.invoiceVoidedOnLabel,
                      gap: gap,
                      value: Text(
                        formatInvoiceDateTime(
                          invoice.voidedAt!,
                          locale: s.language,
                        ),
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  if (meta.isNotEmpty) rule,
                  ...items,
                  // The table closes itself with its own frame: a gap the
                  // height of the rule instead of a second line under it.
                  if (asTable)
                    SizedBox(height: rule.height)
                  else
                    rule,
                  if (featureOn(Feature.discount) && invoice.discountMinor != 0) ...[
                    PaperPair(
                      label: l10n.subtotalLabel,
                      gap: gap,
                      colon: false,
                      value: Text(money.amount(
                        invoice.subtotalMinor,
                        invoice.currencyCode,
                        withCurrency: false,
                      )),
                    ),
                    PaperPair(
                      label: invoice.discountType == DiscountType.percent &&
                              invoice.discountValue != null
                          ? '${l10n.discountLabel} '
                              '${formatBasisPoints(invoice.discountValue!, locale: s.language)}%'
                          : l10n.discountLabel,
                      gap: gap,
                      colon: false,
                      value: Text(money.amount(
                        invoice.discountMinor,
                        invoice.currencyCode,
                        withCurrency: false,
                      )),
                    ),
                  ],
                  // The tax per rate: base and tax, one pair of lines per
                  // rate, as the sale stored them.
                  if (tax != null)
                    for (final line in taxLines(tax, s, l10n))
                      PaperPair(
                        label: line.label,
                        gap: gap,
                        colon: false,
                        labelStyle: line.isTotal ? bold : small,
                        value: Text(
                          money.amount(
                            line.minor,
                            invoice.currencyCode,
                            withCurrency: false,
                          ),
                          style: line.isTotal ? bold : small,
                        ),
                      ),
                  PaperPair(
                    label: l10n.totalLabel,
                    gap: gap,
                    colon: false,
                    labelStyle: bold.copyWith(fontSize: base * 1.3),
                    value: Text(
                      money.amount(invoice.totalMinor, invoice.currencyCode),
                      style: bold.copyWith(fontSize: base * 1.3),
                    ),
                  ),
                  for (final extra in invoice.extraTotals)
                    PaperAtoms(
                      gap: gap * 0.6,
                      alignEnd: true,
                      children: [
                        const Text('≈'),
                        Text(money.amount(extra.totalMinor, extra.currencyCode)),
                      ],
                    ),
                  for (final rate in rates)
                    PaperAtoms(
                      gap: gap * 0.6,
                      alignEnd: true,
                      style: small,
                      children: [
                        // Separate atoms so each "number + currency" pair
                        // keeps its internal order in both directions.
                        Text('${localizeDigits('1', s.language)} '
                            '${money.label(rate.code)}'),
                        const Text('='),
                        Text('${formatRateValue(rate.rate, locale: s.language)} '
                            '${money.label(invoice.baseCurrencyCode)}'),
                      ],
                    ),
                  ..._debtLines(l10n, money, gap: gap, bold: bold),
                  if (featureOn(Feature.vouchers))
                    for (final code in codes) ...[
                      rule,
                      InvoiceCodeBlock(
                        code: code,
                        base: base,
                        language: s.language,
                        showQr: s.printCodeQr,
                      ),
                    ],
                  // The payment QR: after the totals (and the cards), before
                  // the footer.
                  if (paymentQrOnInvoice(s, invoice)) ...[
                    rule,
                    PaymentQrBlock(settings: s, base: base),
                  ],
                  if (contactsAtFoot ||
                      footer.isNotEmpty ||
                      legalFooter.isNotEmpty)
                    rule,
                  if (contactsAtFoot) contactLines!,
                  if (footer.isNotEmpty)
                    Text(footer, textAlign: TextAlign.center),
                  if (legalFooter.isNotEmpty)
                    Text(
                      legalFooter,
                      key: const ValueKey('invoice-legal-footer'),
                      textAlign: TextAlign.center,
                      style: bold.copyWith(fontSize: base * 0.9),
                    ),
                  if (s.showPoweredBy)
                    Padding(
                      padding: EdgeInsets.only(top: gap),
                      child: Text(
                        l10n.poweredByFooter,
                        textAlign: TextAlign.center,
                        style: small,
                      ),
                    ),
                  // An invoice made on the trial says so, in small print.
                  if (s.trialNotice)
                    Padding(
                      padding: EdgeInsets.only(top: gap),
                      child: Text(
                        l10n.invoiceTrialLine,
                        key: const ValueKey('invoice-trial-line'),
                        textAlign: TextAlign.center,
                        style: small,
                      ),
                    ),
                  // DEMO MODE: and so does one of the demo shop.
                  if (s.demoNotice)
                    Padding(
                      padding: EdgeInsets.only(top: gap),
                      child: Text(
                        l10n.demoPaperLine,
                        key: const ValueKey('paper-demo-line'),
                        textAlign: TextAlign.center,
                        style: small,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on InvoiceView {
  /// What the sale did to the customer's account: paid, taken from their
  /// credit balance, left as debt — and, when switched on, their balance
  /// before and after. Nothing at all for a sale that was simply paid in
  /// full by a customer with no balance, and nothing for an invoice saved
  /// before the debt ledger existed.
  List<Widget> _debtLines(
    AppLocalizations l10n,
    InvoiceMoney money, {
    required double gap,
    required TextStyle bold,
  }) {
    final s = settings;
    final currency = invoice.currencyCode;
    final paid = invoice.paidMinor;
    final creditUsed = invoice.creditUsedMinor ?? 0;
    final prev = invoice.prevBalanceBaseMinor;
    final next = invoice.newBalanceBaseMinor;

    // A balance in words: the amount is its own text run, so a neighbouring
    // Arabic word can never reorder "5,000 SYP".
    Widget balance(int baseMinor) => Wrap(
          alignment: WrapAlignment.end,
          spacing: gap * 0.6,
          children: [
            if (baseMinor != 0)
              Text(baseMinor > 0 ? l10n.paperOwes : l10n.paperCredit),
            Text(money.amount(baseMinor.abs(), invoice.baseCurrencyCode)),
          ],
        );

    return [
      if (invoice.hasDebtLines && paid != null) ...[
        if (s.showPaidAmount)
          PaperPair(
            label: l10n.invoicePaidLabel,
            gap: gap,
            colon: false,
            value: Text(money.amount(paid, currency)),
          ),
        if (s.showPaidAmount && creditUsed > 0)
          PaperPair(
            label: l10n.invoiceFromCreditLabel,
            gap: gap,
            colon: false,
            value: Text(money.amount(creditUsed, currency)),
          ),
        if (s.showRemainingAmount)
          PaperPair(
            label: l10n.invoiceRemainingLabel,
            gap: gap,
            colon: false,
            labelStyle: bold,
            value: Text(
              money.amount(invoice.remainingMinor, currency),
              style: bold,
            ),
          ),
      ],
      if (featureOn(Feature.customers) && prev != null && next != null) ...[
        if (s.showPreviousBalance && prev != 0)
          PaperPair(
            label: l10n.previousBalanceLabel,
            gap: gap,
            colon: false,
            value: balance(prev),
          ),
        if (s.showNewBalance && (next != 0 || prev != 0))
          PaperPair(
            label: l10n.newBalanceLabel,
            gap: gap,
            colon: false,
            value: balance(next),
          ),
      ],
    ];
  }
}

/// The shop's tax identity under its name: the address as it is, then each
/// filled field as "label: value" — centered, small, the value kept
/// left-to-right (a tax number is digits).
class PaperIdentityLines extends StatelessWidget {
  const PaperIdentityLines({
    super.key,
    required this.lines,
    required this.gap,
    required this.style,
  });

  final List<(String label, String value)> lines;
  final double gap;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: style,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, value) in lines)
            if (label.isEmpty)
              Text(value, textAlign: TextAlign.center)
            else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: gap * 0.6,
                children: [
                  Text('$label:'),
                  Text(value, textDirection: TextDirection.ltr),
                ],
              ),
        ],
      ),
    );
  }
}

/// One item: its name (with the code when enabled), then the detail line —
/// "qty × price" at the start and the line total at the end. No "=" between
/// them: on a cross-currency line the two amounts are in different
/// currencies, and even on a plain line the equals sign only adds ink.
class _ItemBlock extends StatelessWidget {
  const _ItemBlock({
    required this.item,
    required this.text,
    required this.showCode,
    required this.gap,
    required this.bold,
  });

  final InvoiceItem item;
  final InvoiceLineText text;
  final bool showCode;
  final double gap;
  final TextStyle bold;

  @override
  Widget build(BuildContext context) {
    final code = item.productCode;
    final unitPrice = text.unitPrice;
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
              Expanded(child: Text(item.productName, style: bold)),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Every part is its own text run, so "5,000 SYP" can never
                // be split or reordered by a neighbouring Arabic word, and a
                // narrow paper wraps between parts, not inside one.
                child: Wrap(
                  spacing: gap * 0.6,
                  children: [
                    Text(text.quantity),
                    if (unitPrice != null) ...[
                      const Text('×'),
                      Text(unitPrice),
                    ],
                  ],
                ),
              ),
              SizedBox(width: gap),
              Text(text.total, style: bold),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Label: ........ value", the value pushed to the end edge.
///
/// A NUMBER IS NEVER BROKEN (app 1.4.4). Before, a long amount beside a
/// label on a narrow line broke inside the number ("417,985,72" / "1" at
/// base font 40 on 80 mm). Now, when the value's widest unbreakable part
/// would not fit beside the label, the label gives way: it wraps into the
/// room the value leaves, or — when even its own longest word would not
/// fit there — the value moves to a line of its own under it (made smaller
/// only if it is wider than the whole paper). Every pair that fitted
/// before is built exactly as before.
class PaperPair extends StatelessWidget {
  const PaperPair({
    super.key,
    required this.label,
    required this.value,
    required this.gap,
    this.colon = true,
    this.labelStyle,
  });

  final String label;
  final Widget value;
  final double gap;
  final bool colon;
  final TextStyle? labelStyle;

  /// The most of the line a label may take. A label that fits keeps its
  /// natural width, exactly as before; a long one on a narrow paper at a
  /// large font ("Balance brought forward" on 58 mm) wraps instead of
  /// pushing the value off the paper.
  static const double maxLabelFraction = 0.62;

  /// What the label is squeezed below the room the value leaves, so that
  /// rounding can never hand the value a hair less than it needs.
  static const double _slack = 0.5;

  @override
  Widget build(BuildContext context) {
    final text = colon ? '$label:' : label;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        var labelMax = width * maxLabelFraction;
        final valueMin = _minWidthOf(context, value);
        if (valueMin != null && width.isFinite) {
          final label = _measure(
            context,
            text,
            DefaultTextStyle.of(context).style.merge(labelStyle),
            null,
          );
          final room = width - gap - valueMin;
          // The label's width as the line below lays it out: its own, or
          // the cap when it wraps.
          final labelWidth = label.maxIntrinsicWidth < labelMax
              ? label.maxIntrinsicWidth
              : labelMax;
          final labelWord = label.minIntrinsicWidth;
          label.dispose();
          if (labelWidth > room) {
            if (labelWord <= room - _slack) {
              // The label wraps into the room the value leaves.
              labelMax = room - _slack;
            } else {
              // Not even the label's longest word fits beside the value:
              // the value takes a line of its own, under the label.
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(text, style: labelStyle),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: valueMin <= width
                        ? value
                        : FittedBox(fit: BoxFit.scaleDown, child: value),
                  ),
                ],
              );
            }
          }
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: labelMax),
              child: Text(text, style: labelStyle),
            ),
            SizedBox(width: gap),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: value,
              ),
            ),
          ],
        );
      },
    );
  }

  /// The width [widget] cannot be narrower than without breaking a word
  /// (a number is one word): for a [Text], its widest word; for a [Wrap] of
  /// texts, the widest of theirs. Null for anything else — such a value is
  /// laid out as it always was.
  static double? _minWidthOf(BuildContext context, Widget widget) {
    if (widget is Text) {
      final data = widget.data;
      if (data == null) return null;
      final p = _measure(
        context,
        data,
        DefaultTextStyle.of(context).style.merge(widget.style),
        widget.textDirection,
        textScaler: widget.textScaler,
      );
      final width = p.minIntrinsicWidth;
      p.dispose();
      return width;
    }
    if (widget is Wrap && widget.direction == Axis.horizontal) {
      var widest = 0.0;
      for (final child in widget.children) {
        final width = _minWidthOf(context, child);
        if (width == null) return null;
        if (width > widest) widest = width;
      }
      return widest;
    }
    return null;
  }

  /// [text] laid out the way a [Text] at [context] lays it out.
  static TextPainter _measure(
    BuildContext context,
    String text,
    TextStyle style,
    TextDirection? direction, {
    TextScaler? textScaler,
  }) {
    var effective = style;
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    return TextPainter(
      text: TextSpan(text: text, style: effective),
      textDirection: direction ?? Directionality.of(context),
      textScaler: textScaler ??
          MediaQuery.maybeTextScalerOf(context) ??
          TextScaler.noScaling,
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
  }
}

/// A run of separate text parts on one (wrapping) line.
class PaperAtoms extends StatelessWidget {
  const PaperAtoms({
    super.key,
    required this.children,
    required this.gap,
    this.alignEnd = false,
    this.style,
  });

  final List<Widget> children;
  final double gap;
  final bool alignEnd;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final wrap = Wrap(
      alignment: alignEnd ? WrapAlignment.end : WrapAlignment.start,
      spacing: gap,
      children: children,
    );
    return style == null ? wrap : DefaultTextStyle.merge(style: style, child: wrap);
  }
}

/// A dashed separator drawn on whole pixels with antialiasing off, so every
/// dash is solid black after the 1-bit conversion.
class PaperRule extends StatelessWidget {
  const PaperRule({super.key, required this.thickness, required this.space});

  final double thickness;
  final double space;

  /// The height the rule takes on the paper, its space included.
  double get height => thickness + 2 * space;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: space),
      child: SizedBox(
        height: thickness,
        child: CustomPaint(painter: _DashPainter()),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  static const double _dash = 8;
  static const double _gap = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _ink
      ..isAntiAlias = false;
    for (var x = 0.0; x < size.width; x += _dash + _gap) {
      final end = x + _dash > size.width ? size.width : x + _dash;
      canvas.drawRect(Rect.fromLTRB(x, 0, end, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter oldDelegate) => false;
}

/// The "COPY / نسخة" mark on a reprint: a boxed, letter-spaced line across
/// the top of the paper. A box rather than a colour or a shade, because the
/// only ink a thermal printer has is black and a grey wash comes out as
/// noise after the 1-bit conversion.
class PaperCopyMark extends StatelessWidget {
  const PaperCopyMark({
    super.key,
    required this.label,
    required this.style,
    required this.base,
  });

  final String label;
  final TextStyle style;
  final double base;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: _ink, width: base >= 28 ? 3 : 2),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: base * 0.2),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: style.copyWith(
            fontSize: base * 1.1,
            letterSpacing: base * 0.15,
          ),
        ),
      ),
    );
  }
}

/// The "VOID / ملغاة" stamp of a voided invoice: a heavy double box with the
/// word large and letter-spaced, across the top of the paper. Black lines
/// only, like [PaperCopyMark] — a thermal head has no grey — and heavier
/// than it, so the two are told apart at a glance when a voided invoice is
/// reprinted and carries both.
class PaperVoidMark extends StatelessWidget {
  const PaperVoidMark({
    super.key,
    required this.label,
    required this.style,
    required this.base,
  });

  final String label;
  final TextStyle style;
  final double base;

  @override
  Widget build(BuildContext context) {
    final line = base >= 28 ? 4.0 : 3.0;
    return DecoratedBox(
      key: const ValueKey('paper-void-mark'),
      decoration: BoxDecoration(border: Border.all(color: _ink, width: line)),
      child: Padding(
        padding: EdgeInsets.all(line),
        child: DecoratedBox(
          decoration:
              BoxDecoration(border: Border.all(color: _ink, width: line / 2)),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: base * 0.25),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: style.copyWith(
                fontSize: base * 1.6,
                height: 1.2,
                letterSpacing: base * 0.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One sold card on the paper: the product name, the code in a large
/// fixed-pitch block grouped in fours ("1234 5678 9012 3456"), its serial,
/// its expiry and — when the setting is on — a QR code of the code.
///
/// The code is what the customer will type into the provider's page, often
/// reading it off a thermal print in poor light. So it is big and bold, every
/// character sits in a cell of the same width (the invoice font is not a
/// monospace one; the cells make it read like one), the groups never break
/// in the middle — a narrow paper wraps BETWEEN groups — and the block is
/// left-to-right even on an Arabic invoice.
class InvoiceCodeBlock extends StatelessWidget {
  const InvoiceCodeBlock({
    super.key,
    required this.code,
    required this.base,
    required this.language,
    required this.showQr,
  });

  final InvoiceCode code;

  /// The invoice's base font size, in printer dots.
  final double base;

  /// The INVOICE language.
  final String language;
  final bool showQr;

  @override
  Widget build(BuildContext context) {
    final l10n = lookupAppLocalizations(Locale(language));
    final plain = code.code;
    final small = TextStyle(fontSize: base * 0.8);
    final digits = base * 1.5;
    final serial = code.serial?.trim() ?? '';
    final expiry = code.expiryAt;
    // The masked form is already grouped: "•••• •••• 3456".
    final groups = plain == null ? code.masked.split(' ') : codeGroups(plain);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: base * 0.1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            code.productName,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: base * 0.2),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: digits * 0.45,
              runSpacing: digits * 0.1,
              children: [
                for (final group in groups)
                  _CodeGroup(text: group, fontSize: digits),
              ],
            ),
          ),
          if (code.unreadable)
            Text(
              l10n.invoiceCodeUnreadable,
              textAlign: TextAlign.center,
              style: small,
            ),
          if (serial.isNotEmpty)
            DefaultTextStyle.merge(
              style: small,
              // Two runs: the serial keeps its own order beside Arabic.
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: base * 0.3,
                children: [
                  Text('${l10n.invoiceSerialLabel}:'),
                  Text(serial, textDirection: TextDirection.ltr),
                ],
              ),
            ),
          if (expiry != null)
            Text(
              l10n.invoiceExpiryLabel(
                formatInvoiceDate(expiryLastDay(expiry), locale: language),
              ),
              textAlign: TextAlign.center,
              style: small,
            ),
          if (showQr && plain != null)
            Padding(
              padding: EdgeInsets.only(top: base * 0.3),
              child: Center(
                child: _CodeQr(
                  data: stripCodeSeparators(plain),
                  target: base * 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One group of the code, each character centred in a cell of the same
/// width. A wide letter is scaled down to its cell rather than pushing its
/// neighbours aside.
class _CodeGroup extends StatelessWidget {
  const _CodeGroup({required this.text, required this.fontSize});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final cell = (fontSize * 0.64).roundToDouble();
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.15,
      fontWeight: FontWeight.w700,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final char in text.split(''))
          SizedBox(
            width: cell,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(char, style: style),
            ),
          ),
      ],
    );
  }
}

/// A QR code of the card code, drawn on whole printer dots with antialiasing
/// off — every module is solid black after the 1-bit conversion — and with
/// the quiet zone a scanner needs around it.
class _CodeQr extends StatelessWidget {
  const _CodeQr({required this.data, required this.target});

  final String data;

  /// The side the symbol may take, quiet zone included, in dots.
  final double target;

  static const int _quietModules = 4;

  @override
  Widget build(BuildContext context) {
    final QrImage image;
    try {
      image = QrImage(
        QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M),
      );
    } on Exception {
      // Longer than a QR code can hold: the digits above are the code.
      return const SizedBox.shrink();
    }
    final modules = image.moduleCount;
    var dot = (target / (modules + 2 * _quietModules)).floorToDouble();
    if (dot < 3) dot = 3;
    return Padding(
      padding: EdgeInsets.all(dot * _quietModules),
      child: SizedBox(
        width: dot * modules,
        height: dot * modules,
        child: CustomPaint(painter: _QrPainter(image, dot)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.image, this.dot);

  final QrImage image;
  final double dot;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _ink
      ..isAntiAlias = false;
    for (var row = 0; row < image.moduleCount; row++) {
      for (var col = 0; col < image.moduleCount; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTWH(col * dot, row * dot, dot, dot),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.dot != dot;
}

/// One sold card on a slip of its own — the "print each card on a separate
/// slip" option: for the customer who buys five cards to hand out. The shop
/// name, the card, and the invoice it belongs to.
///
/// Self-contained exactly like [InvoiceView], because it goes through the
/// same off-screen capture.
class CodeSlipView extends StatelessWidget {
  const CodeSlipView({
    super.key,
    required this.invoice,
    required this.code,
    required this.settings,
    this.isCopy = false,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final Invoice invoice;
  final InvoiceCode code;
  final InvoiceSettings settings;
  final bool isCopy;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final l10n = lookupAppLocalizations(Locale(s.language));
    final base = s.baseFontSize.toDouble();
    final gap = base * 0.4;
    final body = TextStyle(
      fontFamily: fontFamilyFor(s.language),
      fontFamilyFallback: fontFallbackFor(s.language),
      fontSize: base,
      height: 1.3,
      color: _ink,
      fontWeight: FontWeight.w500,
      decoration: TextDecoration.none,
    );
    final bold = body.copyWith(fontWeight: FontWeight.w700);
    final rule = PaperRule(thickness: base >= 28 ? 3 : 2, space: base * 0.4);
    final shopName = s.shopName.trim();

    return MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: s.isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: ColoredBox(
          color: _paper,
          child: DefaultTextStyle(
            style: body,
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isCopy) ...[
                    PaperCopyMark(label: l10n.invoiceCopyMark, style: bold, base: base),
                    SizedBox(height: gap),
                  ],
                  // DEMO MODE: a card slip of the demo shop is no card.
                  if (s.demoNotice) ...[
                    PaperCopyMark(
                      key: const ValueKey('paper-demo-mark'),
                      label: l10n.demoPaperMark,
                      style: bold,
                      base: base,
                    ),
                    SizedBox(height: gap),
                  ],
                  if (shopName.isNotEmpty) ...[
                    Text(
                      shopName,
                      textAlign: TextAlign.center,
                      style: bold.copyWith(fontSize: base * 1.2, height: 1.25),
                    ),
                    rule,
                  ],
                  InvoiceCodeBlock(
                    code: code,
                    base: base,
                    language: s.language,
                    showQr: s.printCodeQr,
                  ),
                  rule,
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: gap,
                    children: [
                      Text(
                        l10n.invoiceNoLabel(
                          documentNumber(
                            localizeDigits('${invoice.seriesNo}', s.language),
                            invoice.seriesPrefix,
                          ),
                        ),
                        style: TextStyle(fontSize: base * 0.8),
                      ),
                      Text(
                        formatInvoiceDateTime(
                          invoice.createdAt,
                          locale: s.language,
                        ),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: base * 0.8),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The PIN recovery code on a slip of paper, to be kept away from the phone:
/// the shop name, what the code is, the code itself in the same large
/// fixed-pitch block a card code gets (three groups of four), and the date.
///
/// Self-contained exactly like [InvoiceView]: it goes through the same
/// off-screen capture. Worded in the INVOICE language, like everything else
/// that comes out of the printer.
class RecoverySlipView extends StatelessWidget {
  const RecoverySlipView({
    super.key,
    required this.code,
    required this.settings,
    required this.printedAt,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  /// The recovery code, with or without its dashes.
  final String code;
  final InvoiceSettings settings;
  final DateTime printedAt;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final l10n = lookupAppLocalizations(Locale(s.language));
    final base = s.baseFontSize.toDouble();
    final body = TextStyle(
      fontFamily: fontFamilyFor(s.language),
      fontFamilyFallback: fontFallbackFor(s.language),
      fontSize: base,
      height: 1.3,
      color: _ink,
      fontWeight: FontWeight.w500,
      decoration: TextDecoration.none,
    );
    final bold = body.copyWith(fontWeight: FontWeight.w700);
    final rule = PaperRule(thickness: base >= 28 ? 3 : 2, space: base * 0.4);
    final shopName = s.shopName.trim();

    return MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: s.isRtl ? TextDirection.rtl : TextDirection.ltr,
        child: ColoredBox(
          color: _paper,
          child: DefaultTextStyle(
            style: body,
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (shopName.isNotEmpty)
                    Text(
                      shopName,
                      textAlign: TextAlign.center,
                      style: bold.copyWith(fontSize: base * 1.2, height: 1.25),
                    ),
                  rule,
                  InvoiceCodeBlock(
                    code: InvoiceCode(
                      id: 0,
                      productName: l10n.recoverySlipTitle,
                      code: code,
                      masked: '',
                    ),
                    base: base,
                    language: s.language,
                    showQr: false,
                  ),
                  rule,
                  Text(l10n.recoverySlipHint, textAlign: TextAlign.center),
                  SizedBox(height: base * 0.3),
                  Text(
                    formatInvoiceDateTime(printedAt, locale: s.language),
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: base * 0.8),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
