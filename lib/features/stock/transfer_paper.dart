/// THE PAPER OF A TRANSFER (app 2.0.2, docs/inventory-design.md §10,
/// §13.1): what left one place for another — in the APP language, without a
/// single price, with two lines to sign: the one who hands it over and the
/// one who takes it. Printed, shared or sent by WhatsApp through the
/// pipeline of every other paper.
library;

import 'package:flutter/widgets.dart';

import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../l10n/generated/app_localizations.dart';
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

/// The transfer for the output pipeline: the receipt strip (shared as a
/// picture or a PDF), no A4 form.
LedgerPaper transferPaper(TransferPaper paper) => LedgerPaper(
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
