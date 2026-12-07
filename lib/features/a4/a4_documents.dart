/// THE FOUR A4 DOCUMENTS (wholesale, app version 1.1.0): the invoice, the
/// return, the payment receipt and the account statement, each on the one
/// A4 page of a4_layout.dart.
///
/// What each one prints follows its thermal paper line for line — the same
/// toggles, the same debt lines, the same extra-currency totals and rates,
/// the same wording of a cross-currency line — so a shop that switches a
/// document to A4 gets the document it knows, on a bigger page.
library;

import 'package:pdf/widgets.dart' as pw;

import '../invoice/cashier_line.dart';
import '../../core/format/document_number.dart';
import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/money/money_format.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/voucher_format.dart';
import '../../domain/models/cart.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_return.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_papers.dart' show ReceiptData, StatementData;
import '../debts/debt_text.dart';
import '../invoice/invoice_text.dart';
import '../invoice/payment_qr.dart';
import 'a4_layout.dart';
import 'a4_output.dart';
import '../invoice/legal_text.dart';
import '../../domain/models/legal_settings.dart';

// ---- The invoice ---------------------------------------------------------

/// An invoice on A4: the customer block and the invoice's number, date and
/// (when switched on) price level; the table `#, item, unit/package, qty,
/// unit price, total`; discount and total; the total in the extra
/// currencies with the rates used; what the sale did to the customer's
/// account; the sold card [codes]; the payment QR; the notes; the signature
/// lines.
///
/// A cross-currency line prints as the thermal invoice prints it: the
/// ORIGINAL unit price with its currency, the converted total with the
/// invoice's.
pw.Document buildA4Invoice(
  Invoice invoice, {
  required A4Context context,
  bool copy = false,
  List<InvoiceCode> codes = const [],
}) {
  final kit = A4Kit(context);
  final s = kit.s;
  final l10n = kit.l10n;
  final code = invoice.currencyCode;
  final customerName = invoice.customerName?.trim() ?? '';
  final customerPhone = invoice.customerPhone?.trim() ?? '';
  final customerAddress = invoice.customerAddress?.trim() ?? '';
  final accountNumber = invoice.accountNumber?.trim() ?? '';
  final accountProvider = invoice.accountProvider?.trim() ?? '';
  final level = invoice.priceLevelName?.trim() ?? '';
  final cashier = printedCashierName(s, invoice.cashierName);
  final customers = featureOn(Feature.customers);

  final party = [
    if (customers && s.showCustomerName && customerName.isNotEmpty)
      A4Field(l10n.invoiceCustomerLabel, customerName, bold: true),
    if (customers && s.showCustomerPhone && customerPhone.isNotEmpty)
      A4Field(l10n.invoicePhoneLabel, customerPhone),
    // The address goes with the name: a paper that hides who the customer
    // is does not say where they are.
    if (customers && s.showCustomerName && customerAddress.isNotEmpty)
      A4Field(l10n.a4AddressLabel, customerAddress),
    if (featureOn(Feature.accounts) &&
        s.showAccountNumber &&
        accountNumber.isNotEmpty)
      A4Field(
        l10n.invoiceAccountLabel,
        [
          if (accountProvider.isNotEmpty) accountProvider,
          s.maskAccountNumber ? maskAllButLast4(accountNumber) : accountNumber,
        ].join(' '),
      ),
  ];
  final meta = [
    A4Field(l10n.dateLabel, kit.dateTime(invoice.createdAt)),
    if (invoice.isVoided)
      A4Field(l10n.invoiceVoidedOnLabel, kit.dateTime(invoice.voidedAt!)),
    // Who sold (users, 1.3.0) — only when the shop prints it.
    if (cashier.isNotEmpty) A4Field(l10n.deviceCashierLabel, cashier),
    if (featureOn(Feature.priceLevels) && s.showPriceLevel && level.isNotEmpty)
      A4Field(l10n.a4PriceLevelLabel, level),
  ];

  final columns = [
    A4Column(l10n.a4ColNo, fixed: 24, align: A4Align.center),
    A4Column(l10n.a4ColItem, flex: 5),
    if (s.showUnit) A4Column(l10n.a4ColUnit, flex: 1.9),
    A4Column(l10n.a4ColQty, flex: 1.3, align: A4Align.end),
    if (s.showUnitPrice)
      A4Column(l10n.a4ColUnitPrice, flex: 2.3, align: A4Align.end),
    A4Column(l10n.a4ColTotal, flex: 2.5, align: A4Align.end),
  ];
  final rows = [
    for (final (index, item) in invoice.items.indexed)
      _invoiceRow(kit, invoice, item, index + 1),
  ];

  final rates = invoiceRatesUsed(invoice);
  final tax = invoice.tax;
  // The document's own title (Legal & tax): when there is one it is the
  // heading and the number moves under it.
  final title = legalText(s, LegalText.titleA4, l10n);
  final numberLine = l10n.invoiceNoLabel(
    documentNumber(kit.digits(invoice.seriesNo), invoice.seriesPrefix),
  );
  final totals = <pw.Widget>[
    if (featureOn(Feature.discount) && invoice.discountMinor != 0) ...[
      kit.pair(
        l10n.subtotalLabel,
        kit.amount(invoice.subtotalMinor, code, withCurrency: false),
      ),
      kit.pair(
        invoice.discountType == DiscountType.percent &&
                invoice.discountValue != null
            ? '${l10n.discountLabel} '
                '${formatBasisPoints(invoice.discountValue!, locale: kit.language)}%'
            : l10n.discountLabel,
        kit.amount(invoice.discountMinor, code, withCurrency: false),
      ),
      kit.rule(space: 2),
    ],
    // The tax per rate — base and tax — as the sale stored it.
    if (tax != null) ...[
      for (final line in taxLines(tax, s, l10n))
        kit.pair(
          line.label,
          kit.amount(
            line.minor,
            code,
            withCurrency: false,
            bold: line.isTotal,
          ),
          bold: line.isTotal,
        ),
      kit.rule(space: 2),
    ],
    kit.pair(
      l10n.totalLabel,
      kit.amount(invoice.totalMinor, code, size: 12.5, bold: true),
      bold: true,
      size: 12.5,
    ),
    for (final extra in invoice.extraTotals)
      kit.aligned(
        kit.atoms([
          kit.atom('≈'),
          kit.amount(extra.totalMinor, extra.currencyCode),
        ]),
        A4Align.end,
      ),
    for (final rate in rates)
      kit.aligned(
        kit.rateLine(
          rate.code,
          formatRateValue(rate.rate, locale: kit.language),
          invoice.baseCurrencyCode,
        ),
        A4Align.end,
      ),
    ..._invoiceDebtLines(kit, invoice),
  ];

  return buildA4Document(
    kit,
    heading: title.isEmpty ? numberLine : title,
    subheading: title.isEmpty ? null : numberLine,
    legalFooter: true,
    meta: meta,
    party: party,
    copy: copy,
    archived: invoice.fromArchive,
    voided: invoice.isVoided,
    // Never on a voided invoice, and with "only when something is left to
    // pay" only on a sale that left a remainder: the thermal rule.
    paymentQr: paymentQrOnInvoice(s, invoice),
    body: [kit.table(columns, rows)],
    totals: totals,
    notes: [s.a4Notes, invoice.note ?? ''],
    after: [
      if (featureOn(Feature.vouchers) && codes.isNotEmpty) ...[
        pw.SizedBox(height: 12),
        kit.heading(l10n.a4CardCodesTitle),
        _codesTable(kit, codes),
      ],
    ],
  );
}

List<pw.Widget> _invoiceRow(
  A4Kit kit,
  Invoice invoice,
  InvoiceItem item,
  int number,
) {
  final s = kit.s;
  final code = item.productCode;
  final cross = item.origCurrencyCode != invoice.currencyCode;
  final unit = item.unitName?.trim() ?? '';
  final factor = item.packageFactorThousandths;
  final baseUnit = item.baseUnitName?.trim() ?? '';
  return [
    kit.cellText(kit.digits(number), align: A4Align.center),
    kit.cell(
      pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          kit.text(item.productName, size: 9),
          if (s.showItemCode && code != null && code.isNotEmpty)
            kit.text(code, size: 7.5),
        ],
      ),
    ),
    if (s.showUnit)
      kit.cell(
        pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            kit.text(unit, size: 9),
            // A line sold by the package says what the package holds:
            // "× 12 piece".
            if (factor != null)
              kit.atoms(
                [
                  kit.atom('×', size: 7.5),
                  kit.atom(
                    formatQuantity(factor, locale: kit.language),
                    size: 7.5,
                  ),
                  if (baseUnit.isNotEmpty) kit.atom(baseUnit, size: 7.5),
                ],
                gap: 2,
              ),
          ],
        ),
      ),
    kit.cellText(
      formatQuantity(item.qtyThousandths, locale: kit.language),
      align: A4Align.end,
    ),
    if (s.showUnitPrice)
      kit.cell(
        cross
            ? kit.amount(item.origUnitPriceMinor, item.origCurrencyCode, size: 9)
            : kit.amount(
                item.unitPriceMinor,
                invoice.currencyCode,
                withCurrency: false,
                size: 9,
              ),
      ),
    kit.cell(
      kit.amount(
        item.lineTotalMinor,
        invoice.currencyCode,
        // As on the thermal invoice: the total names its currency only
        // beside a price in another one.
        withCurrency: cross && s.showUnitPrice,
        size: 9,
        bold: true,
      ),
    ),
  ];
}

/// What the sale did to the customer's account — the thermal invoice's own
/// lines, under the same conditions (see `InvoiceView`): paid, taken from
/// the credit balance, left as debt, and the balance before and after.
List<pw.Widget> _invoiceDebtLines(A4Kit kit, Invoice invoice) {
  final s = kit.s;
  final l10n = kit.l10n;
  final currency = invoice.currencyCode;
  final paid = invoice.paidMinor;
  final creditUsed = invoice.creditUsedMinor ?? 0;
  final prev = invoice.prevBalanceBaseMinor;
  final next = invoice.newBalanceBaseMinor;
  final lines = <pw.Widget>[
    if (invoice.hasDebtLines && paid != null) ...[
      if (s.showPaidAmount)
        kit.pair(l10n.invoicePaidLabel, kit.amount(paid, currency)),
      if (s.showPaidAmount && creditUsed > 0)
        kit.pair(
          l10n.invoiceFromCreditLabel,
          kit.amount(creditUsed, currency),
        ),
      if (s.showRemainingAmount)
        kit.pair(
          l10n.invoiceRemainingLabel,
          kit.amount(invoice.remainingMinor, currency, bold: true),
          bold: true,
        ),
    ],
    if (featureOn(Feature.customers) && prev != null && next != null) ...[
      if (s.showPreviousBalance && prev != 0)
        kit.pair(
          l10n.previousBalanceLabel,
          kit.balance(prev, invoice.baseCurrencyCode),
        ),
      if (s.showNewBalance && (next != 0 || prev != 0))
        kit.pair(
          l10n.newBalanceLabel,
          kit.balance(next, invoice.baseCurrencyCode),
        ),
    ],
  ];
  return lines.isEmpty ? lines : [kit.rule(space: 2), ...lines];
}

/// The prepaid cards the invoice sold: the product, the code in groups of
/// four (always left to right), its serial and its last day.
pw.Widget _codesTable(A4Kit kit, List<InvoiceCode> codes) {
  final l10n = kit.l10n;
  return kit.table(
    [
      A4Column(l10n.a4ColItem, flex: 3),
      A4Column(l10n.columnsCodeOnly, flex: 4),
      A4Column(l10n.invoiceSerialLabel, flex: 2.4),
    ],
    [
      for (final code in codes)
        [
          kit.cellText(code.productName),
          kit.cell(
            pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                kit.text(
                  code.code == null ? code.masked : groupCode(code.code!),
                  size: 11,
                  bold: true,
                ),
                if (code.unreadable)
                  kit.text(l10n.invoiceCodeUnreadable, size: 7.5),
                if (code.expiryAt != null)
                  kit.text(
                    l10n.invoiceExpiryLabel(
                      kit.date(expiryLastDay(code.expiryAt!)),
                    ),
                    size: 7.5,
                  ),
              ],
            ),
          ),
          kit.cellText(code.serial?.trim() ?? ''),
        ],
    ],
  );
}

// ---- The return ----------------------------------------------------------

String _refundMethodLabel(AppLocalizations l10n, RefundMethod method) =>
    switch (method) {
      RefundMethod.cash => l10n.refundMethodCash,
      RefundMethod.debt => l10n.refundMethodDebt,
      RefundMethod.credit => l10n.refundMethodCredit,
    };

/// A return document on A4: its number, the invoice it returns from, the
/// customer, the returned lines, the refund and how it was given back, the
/// reason. Never a payment QR: a return asks nobody to pay.
pw.Document buildA4Return(
  InvoiceReturn document, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final s = kit.s;
  final l10n = kit.l10n;
  final code = document.currencyCode;
  final name = document.customerName?.trim() ?? '';
  final phone = document.customerPhone?.trim() ?? '';
  // A refund given back two ways says each amount; given back one way, it
  // only names the way.
  final parts = [
    if (document.debtMinor > 0) (RefundMethod.debt, document.debtMinor),
    if (document.creditMinor > 0) (RefundMethod.credit, document.creditMinor),
    if (document.cashMinor > 0) (RefundMethod.cash, document.cashMinor),
  ];

  final columns = [
    A4Column(l10n.a4ColNo, fixed: 24, align: A4Align.center),
    A4Column(l10n.a4ColItem, flex: 5),
    if (s.showUnit) A4Column(l10n.a4ColUnit, flex: 1.9),
    A4Column(l10n.a4ColQty, flex: 1.4, align: A4Align.end),
    A4Column(l10n.a4ColRefund, flex: 2.6, align: A4Align.end),
  ];
  final rows = [
    for (final (index, item) in document.items.indexed)
      [
        kit.cellText(kit.digits(index + 1), align: A4Align.center),
        kit.cell(
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              kit.text(item.productName, size: 9),
              if (s.showItemCode &&
                  item.productCode != null &&
                  item.productCode!.isNotEmpty)
                kit.text(item.productCode!, size: 7.5),
            ],
          ),
        ),
        if (s.showUnit) kit.cellText(item.unitName?.trim() ?? ''),
        kit.cellText(
          formatQuantity(item.qtyThousandths, locale: kit.language),
          align: A4Align.end,
        ),
        kit.cell(
          kit.amount(
            item.refundMinor,
            code,
            withCurrency: false,
            size: 9,
            bold: true,
          ),
        ),
      ],
  ];

  return buildA4Document(
    kit,
    heading: l10n.returnNoLabel(
      documentNumber(kit.digits(document.seriesNo), document.seriesPrefix),
    ),
    subheading: l10n.returnFromInvoice(
      documentNumber(
        kit.digits(document.invoiceSeriesNo),
        document.invoiceSeriesPrefix,
      ),
    ),
    legalFooter: true,
    meta: [
      A4Field(l10n.dateLabel, kit.dateTime(document.createdAt)),
      if (printedCashierName(s, document.cashierName).isNotEmpty)
        A4Field(
          l10n.deviceCashierLabel,
          printedCashierName(s, document.cashierName),
        ),
    ],
    party: [
      if (s.showCustomerName && name.isNotEmpty)
        A4Field(l10n.invoiceCustomerLabel, name, bold: true),
      if (s.showCustomerPhone && phone.isNotEmpty)
        A4Field(l10n.invoicePhoneLabel, phone),
    ],
    copy: copy,
    archived: document.fromArchive,
    body: [kit.table(columns, rows)],
    notesTitle: l10n.reasonLabel,
    notes: [document.reason ?? ''],
    totals: [
      kit.pair(
        l10n.returnRefundTotal,
        kit.amount(document.refundMinor, code, size: 12.5, bold: true),
        bold: true,
        size: 12.5,
      ),
      if (parts.length == 1)
        kit.pair(
          l10n.returnRefundMethod,
          kit.text(_refundMethodLabel(l10n, parts.single.$1)),
        )
      else
        for (final (method, amount) in parts)
          kit.pair(
            _refundMethodLabel(l10n, method),
            kit.amount(amount, code),
          ),
    ],
  );
}

// ---- The payment receipt -------------------------------------------------

/// A payment receipt on A4: who paid, the balance before, the amount (and
/// what was handed over when it was another currency, with the rate), how,
/// and the balance after. A reversed payment is stamped CANCELLED.
pw.Document buildA4Receipt(
  ReceiptData receipt, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final s = kit.s;
  final l10n = kit.l10n;
  final payment = receipt.payment;
  final baseCode = receipt.baseCurrencyCode;
  final phone = receipt.customerPhone?.trim() ?? '';
  final address = receipt.customerAddress?.trim() ?? '';
  final before = payment.balanceBeforeBaseMinor;
  final after = payment.balanceAfterBaseMinor;
  final origCode = payment.origCurrencyCode;
  final origAmount = payment.origAmountMinor;
  final origRate = payment.origRate;
  final method = payment.paymentMethod;
  final receiptNo = payment.receiptSeriesNo;

  return buildA4Document(
    kit,
    heading: receiptNo == null
        ? l10n.receiptTitle
        : l10n.receiptNoLabel(
            documentNumber(kit.digits(receiptNo), payment.seriesPrefix),
          ),
    meta: [
      A4Field(l10n.dateLabel, kit.dateTime(payment.createdAt)),
      if (printedCashierName(s, payment.cashierName).isNotEmpty)
        A4Field(
          l10n.deviceCashierLabel,
          printedCashierName(s, payment.cashierName),
        ),
    ],
    party: [
      A4Field(
        l10n.receiptReceivedFrom,
        receipt.customerName.trim(),
        bold: true,
      ),
      if (s.showCustomerPhone && phone.isNotEmpty)
        A4Field(l10n.invoicePhoneLabel, phone),
      if (address.isNotEmpty) A4Field(l10n.a4AddressLabel, address),
    ],
    copy: copy,
    cancelled: payment.isReversed,
    paymentQr: paymentQrOnReceipt(
      s,
      balanceAfterBaseMinor: after,
      reversed: payment.isReversed,
    ),
    totalsWidth: 290,
    notesTitle: l10n.receiptNoteLabel,
    notes: [payment.note ?? ''],
    totals: [
      if (before != null)
        kit.pair(
          l10n.previousBalanceLabel,
          kit.balance(before, baseCode),
        ),
      kit.pair(
        l10n.receiptAmountLabel,
        kit.amount(
          payment.amountBaseMinor,
          baseCode,
          size: 12.5,
          bold: true,
        ),
        bold: true,
        size: 12.5,
      ),
      if (origCode != null && origAmount != null) ...[
        kit.pair(l10n.receiptPaidAs, kit.amount(origAmount, origCode)),
        if (origRate != null)
          kit.aligned(
            kit.rateLine(
              origCode,
              formatRateValue(origRate, locale: kit.language),
              baseCode,
            ),
            A4Align.end,
          ),
      ],
      if (method != null)
        kit.pair(
          l10n.receiptMethodLabel,
          kit.text(paymentMethodLabel(l10n, method)),
        ),
      if (after != null) ...[
        kit.rule(space: 2),
        kit.pair(
          l10n.newBalanceLabel,
          kit.balance(after, baseCode, bold: true),
          bold: true,
        ),
      ],
    ],
  );
}

// ---- The account statement -----------------------------------------------

/// An account statement on A4: the period, the balance brought forward,
/// every entry with its debit or credit and the RUNNING BALANCE after it,
/// the totals and the closing balance — as many pages as the period needs.
pw.Document buildA4Statement(
  StatementData data, {
  required A4Context context,
  bool copy = false,
}) {
  final kit = A4Kit(context);
  final s = kit.s;
  final l10n = kit.l10n;
  final statement = data.statement;
  final baseCode = data.baseCurrencyCode;
  final phone = data.customerPhone?.trim() ?? '';
  final address = data.customerAddress?.trim() ?? '';
  final from = statement.from;
  // The last day of the range is the day BEFORE its exclusive end.
  final lastDay = statement.to?.toLocal().subtract(const Duration(days: 1));
  final String period;
  if (from == null && lastDay == null) {
    period = l10n.statementWholeAccount;
  } else if (from == null) {
    period = l10n.statementUntil(kit.date(lastDay!));
  } else {
    final first = kit.date(from);
    final last = kit.date(lastDay ?? data.printedAt);
    // Two dates in one left-to-right text: on an Arabic page the first one
    // is written last, so that it sits on the right, where reading starts.
    period = kit.rtl ? '$last — $first' : '$first — $last';
  }

  pw.Widget money(int minor, {bool bold = false}) => kit.cell(
        kit.amount(minor, baseCode, withCurrency: false, size: 9, bold: bold),
      );
  pw.Widget running(int balance, {bool bold = false}) => kit.cell(
        kit.balance(balance, baseCode, withCurrency: false, size: 9, bold: bold),
      );
  final empty = kit.cellText('');

  final columns = [
    A4Column(l10n.dateLabel, flex: 1.9),
    A4Column(l10n.a4ColDescription, flex: 4.2),
    A4Column(l10n.ledgerDebit, flex: 2.2, align: A4Align.end),
    A4Column(l10n.ledgerCredit, flex: 2.2, align: A4Align.end),
    A4Column(l10n.balanceLabel, flex: 2.7, align: A4Align.end),
  ];
  final rows = [
    [
      empty,
      kit.cellText(l10n.statementOpening, bold: true),
      empty,
      empty,
      running(statement.openingBalanceBaseMinor, bold: true),
    ],
    for (final line in statement.lines)
      [
        kit.cellText(kit.date(line.entry.createdAt)),
        // A cancelled entry and its reversal both stay on the statement —
        // the account really did go up and down — the cancelled one marked.
        kit.cellText(
          line.entry.isReversed
              ? '${describeEntry(l10n, line.entry, locale: kit.language)} '
                  '(${l10n.entryReversed})'
              : describeEntry(l10n, line.entry, locale: kit.language),
        ),
        line.entry.isDebit ? money(line.entry.amountBaseMinor) : empty,
        line.entry.isDebit ? empty : money(line.entry.amountBaseMinor),
        running(line.balanceAfterBaseMinor),
      ],
    [
      empty,
      kit.cellText(l10n.statementClosing, bold: true),
      money(statement.totalDebitsBaseMinor, bold: true),
      money(statement.totalCreditsBaseMinor, bold: true),
      running(statement.closingBalanceBaseMinor, bold: true),
    ],
  ];

  return buildA4Document(
    kit,
    heading: l10n.accountStatement,
    meta: [
      A4Field(l10n.a4PeriodLabel, period),
      A4Field(l10n.a4PrintedOnLabel, kit.dateTime(data.printedAt)),
    ],
    party: [
      A4Field(l10n.invoiceCustomerLabel, data.customerName.trim(), bold: true),
      if (s.showCustomerPhone && phone.isNotEmpty)
        A4Field(l10n.invoicePhoneLabel, phone),
      if (address.isNotEmpty) A4Field(l10n.a4AddressLabel, address),
    ],
    copy: copy,
    paymentQr: paymentQrOnStatement(
      s,
      closingBalanceBaseMinor: statement.closingBalanceBaseMinor,
    ),
    body: [
      kit.table(columns, rows, shadedLast: 1),
      if (statement.lines.isEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: kit.aligned(
            kit.text(l10n.statementNoEntries),
            A4Align.center,
          ),
        ),
    ],
    totals: [
      kit.pair(
        l10n.statementTotalDebits,
        kit.amount(statement.totalDebitsBaseMinor, baseCode),
      ),
      kit.pair(
        l10n.statementTotalCredits,
        kit.amount(statement.totalCreditsBaseMinor, baseCode),
      ),
      kit.rule(space: 2),
      kit.pair(
        l10n.statementClosing,
        kit.balance(
          statement.closingBalanceBaseMinor,
          baseCode,
          size: 11.5,
          bold: true,
        ),
        bold: true,
        size: 11.5,
      ),
    ],
  );
}

// ---- As papers for the output pipeline -----------------------------------

/// An invoice as an [A4Paper]. [codes] fetches the card codes it sold, in
/// the clear, when the document is made (`InvoiceOutput.codesOf`) — they
/// are handed to the page and dropped.
A4Paper invoiceA4Paper(
  Invoice invoice, {
  Future<List<InvoiceCode>> Function()? codes,
}) =>
    A4Paper(
      kind: DocumentKind.invoice,
      fileName: 'invoice-'
          '${documentFileNumber(invoice.seriesNo, invoice.seriesPrefix)}',
      caption: (l10n) => l10n.invoiceNoLabel(
        documentNumber('${invoice.seriesNo}', invoice.seriesPrefix),
      ),
      customerPhone: invoice.customerPhone,
      build: (context, {required copy}) async => buildA4Invoice(
        invoice,
        context: context,
        copy: copy,
        codes: codes == null ? const [] : await codes(),
      ),
    );
