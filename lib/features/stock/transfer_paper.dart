/// THE PAPER OF A TRANSFER (app 2.0.2, docs/inventory-design.md §10,
/// §13.1): what left one place for another — in the APP language, without a
/// single price, with two lines to sign: the one who hands it over and the
/// one who takes it. Printed, shared or sent by WhatsApp through the
/// pipeline of every other paper.
library;

import 'package:flutter/widgets.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../config/wholesale.dart';
import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_layout.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../invoice/cashier_line.dart';
import '../invoice/invoice_providers.dart';
import '../invoice/invoice_text.dart';
import '../invoice/invoice_view.dart';
import 'stock_text.dart';

/// What the paper of a transfer says.
class TransferPaper {
  const TransferPaper({
    required this.no,
    this.prefix,
    required this.at,
    required this.from,
    required this.to,
    required this.language,
    required this.lines,
    this.userName,
    this.note,
    this.cancelled = false,
  });

  final int no;
  final String? prefix;
  final DateTime at;

  /// The names of the two places, in [language].
  final String from;
  final String to;

  /// The app's language: the paper goes with the goods, not to a customer.
  final String language;
  final List<TransferPaperLine> lines;
  final String? userName;
  final String? note;
  final bool cancelled;
}

class TransferPaperLine {
  const TransferPaperLine({
    required this.name,
    required this.qtyThousandths,
    this.unitName,
  });

  final String name;
  final int qtyThousandths;
  final String? unitName;
}

class TransferPaperView extends StatelessWidget {
  const TransferPaperView({
    super.key,
    required this.paper,
    required this.render,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.isCopy = false,
  });

  final TransferPaper paper;
  final InvoiceRenderContext render;
  final EdgeInsets padding;
  final bool isCopy;

  @override
  Widget build(BuildContext context) {
    final s = render.settings.copyWith(language: paper.language);
    final p = paper;
    final user = printedCashierName(s, p.userName);
    final note = p.note?.trim() ?? '';
    final words = lookupAppLocalizations(Locale(s.language));
    return PaperFrame(
      settings: s,
      logo: render.logo,
      padding: padding,
      isCopy: isCopy,
      cancelled: p.cancelled,
      title: words.xfrPaperTitle,
      builder: (style) {
        final l10n = style.l10n;
        final gap = style.gap;
        Widget pair(String label, String value, {bool bold = false}) =>
            PaperPair(
              label: label,
              gap: gap,
              value: Text(value, style: bold ? style.bold : null),
            );
        Widget signature(String label) => Padding(
              padding: EdgeInsets.only(top: gap * 3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label),
                  SizedBox(height: gap * 4),
                  Container(height: 1.5, color: const Color(0xFF000000)),
                ],
              ),
            );
        return [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: gap,
            children: [
              Text(
                l10n.xfrPaperNo(
                  documentNumber(localizeDigits('${p.no}', s.language), p.prefix),
                ),
                style: style.bold,
              ),
              Text(
                formatInvoiceDateTime(p.at, locale: s.language),
                textDirection: TextDirection.ltr,
              ),
            ],
          ),
          if (user.isNotEmpty) pair(l10n.deviceCashierLabel, user),
          style.rule,
          pair(l10n.xfrFrom, p.from, bold: true),
          pair(l10n.xfrTo, p.to, bold: true),
          style.rule,
          for (final line in p.lines)
            Padding(
              padding: EdgeInsets.symmetric(vertical: gap * 0.25),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(line.name, style: style.bold)),
                  SizedBox(width: gap),
                  Text(
                    stockQty(
                      line.qtyThousandths,
                      line.unitName,
                      locale: s.language,
                    ),
                  ),
                ],
              ),
            ),
          style.rule,
          pair(
            l10n.xfrPaperLines,
            formatMinor(p.lines.length, decimals: 0, locale: s.language),
          ),
          if (note.isNotEmpty) pair(l10n.receiptNoteLabel, note),
          signature(l10n.xfrPaperHandedOver),
          signature(l10n.xfrPaperTakenOver),
        ];
      },
    );
  }
}

/// The transfer as an A4 page (app 2.0.5): what the strip says — the two
/// places, every product with its quantity, no price — with the two lines to
/// sign beside each other at the end.
pw.Document buildA4Transfer(
  TransferPaper paper, {
  required A4Context context,
  bool copy = false,
}) {
  final p = paper;
  // In the app's language, like the strip.
  final kit = A4Kit(
    A4Context(
      settings: context.settings.copyWith(language: p.language),
      currencies: context.currencies,
      fonts: context.fonts,
    ),
  );
  final l10n = kit.l10n;
  final user = printedCashierName(kit.s, p.userName);
  final columns = [
    A4Column(l10n.a4ColNo, fixed: 24, align: A4Align.center),
    A4Column(l10n.a4ColItem, flex: 6),
    A4Column(l10n.a4ColUnit, flex: 2),
    A4Column(l10n.a4ColQty, flex: 2, align: A4Align.end),
  ];
  return buildA4Document(
    kit,
    heading: l10n.xfrPaperNo(documentNumber(kit.digits(p.no), p.prefix)),
    meta: [
      A4Field(l10n.dateLabel, kit.dateTime(p.at)),
      if (user.isNotEmpty) A4Field(l10n.deviceCashierLabel, user),
    ],
    party: [
      A4Field(l10n.xfrFrom, p.from, bold: true),
      A4Field(l10n.xfrTo, p.to, bold: true),
    ],
    copy: copy,
    cancelled: p.cancelled,
    body: [
      kit.table(columns, [
        for (final (index, line) in p.lines.indexed)
          [
            kit.cellText(kit.digits(index + 1), align: A4Align.center),
            kit.cellText(line.name),
            kit.cellText(line.unitName?.trim() ?? ''),
            kit.cellText(
              formatQuantity(line.qtyThousandths, locale: kit.language),
              align: A4Align.end,
              bold: true,
            ),
          ],
      ]),
    ],
    notesTitle: l10n.receiptNoteLabel,
    notes: [p.note ?? ''],
    totals: [
      kit.pair(
        l10n.xfrPaperLines,
        kit.text(kit.digits(p.lines.length), bold: true),
        bold: true,
      ),
    ],
    signedBy: (l10n.xfrPaperHandedOver, l10n.xfrPaperTakenOver),
  );
}

/// The transfer for the output pipeline: the receipt strip (shared as a
/// picture or a PDF), or an A4 page where this device prints transfers so.
LedgerPaper transferPaper(TransferPaper paper) => LedgerPaper(
      kind: DocumentKind.transfer,
      a4: (context, {required copy}) =>
          buildA4Transfer(paper, context: context, copy: copy),
      fileName: 'transfer-${documentFileNumber(paper.no, paper.prefix)}',
      caption: (l10n) => '${l10n.xfrPaperNo(documentNumber('${paper.no}', paper.prefix))}'
          ' — ${paper.from} → ${paper.to}',
      build: (c, {padding, required copy}) => TransferPaperView(
        paper: paper,
        render: c,
        isCopy: copy,
        padding: padding ?? const EdgeInsets.symmetric(vertical: 8),
      ),
    );
