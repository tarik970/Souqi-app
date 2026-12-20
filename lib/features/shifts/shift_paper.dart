import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../config/wholesale.dart';
import '../../core/money/money_format.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_layout.dart';
import '../a4/a4_output.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../invoice/invoice_text.dart';
import '../invoice/invoice_view.dart';
import 'shift_text.dart';

/// THE SHIFT REPORT (the "Z-report") — the paper a closed shift leaves:
/// whose it was, when, and per currency what the drawer started with, what
/// moved, what it should have held, what was counted and the difference;
/// then the shift's sales figures, every cash in / cash out with its reason,
/// the adjustments made since and the note.
///
/// ONE SET OF WORDS ([ShiftWords]) for the screen, the receipt strip and the
/// A4 page. Like the daily summary it is the OWNER'S paper: worded in the
/// APP language, not the invoice language.

ShiftWords _paperWords(
  AppLocalizations l10n, {
  required InvoiceSettings settings,
  required Map<String, Currency> currencies,
  required String language,
}) {
  final money = InvoiceMoney(
    currencies: currencies,
    display: settings.currencyDisplay,
    locale: language,
  );
  return ShiftWords(l10n, language: language, money: money.amount);
}

/// The shift report on the receipt strip, on the frame of every paper of
/// the app ([PaperFrame]).
class ShiftReportView extends StatelessWidget {
  const ShiftReportView({
    super.key,
    required this.shift,
    required this.settings,
    required this.currencies,
    required this.language,
    this.logo,
    this.isCopy = false,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final Shift shift;

  /// The shop's paper settings (width, font size, header); their language
  /// is replaced by [language].
  final InvoiceSettings settings;
  final Map<String, Currency> currencies;
  final String language;
  final ui.Image? logo;
  final bool isCopy;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final l10n = lookupAppLocalizations(Locale(language));
    final words = _paperWords(
      l10n,
      settings: settings,
      currencies: currencies,
      language: language,
    );
    final closedAt = shift.closedAt;
    final closedBy = shift.closedByName?.trim() ?? '';
    final summary = shift.summary;
    final note = shift.note?.trim() ?? '';
    final movements = [
      for (final move in shift.movements)
        if (move.kind != CashMovementKind.adjustment) move,
    ];
    final adjustments = shift.adjustments.toList();
    final total = shift.differenceBaseMinor;

    return PaperFrame(
      settings: settings.copyWith(language: language),
      logo: logo,
      padding: padding,
      isCopy: isCopy,
      title: l10n.shiftReportTitle,
      builder: (style) {
        final gap = style.gap;
        Widget pair(ShiftLine line, {bool small = false}) => PaperPair(
              label: line.label,
              gap: gap,
              colon: false,
              labelStyle: line.strong
                  ? style.bold
                  : small
                      ? style.small
                      : null,
              value: Text(
                line.value,
                style: line.strong
                    ? style.bold
                    : small
                        ? style.small
                        : null,
                textAlign: TextAlign.end,
              ),
            );
        Widget field(String label, String value) => PaperPair(
              label: label,
              gap: gap,
              value: Text(value, textAlign: TextAlign.end),
            );
        Widget movement(CashMovement move) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                pair((
                  label: '${shiftClock(move.createdAt, language)} '
                      '${words.movementKind(move.kind)}',
                  value: words.movementAmount(move),
                  strong: false,
                )),
                Text(move.reason, style: style.small),
              ],
            );

        return [
          Text(
            words.number(shift),
            textAlign: TextAlign.center,
            style: style.bold,
          ),
          field(l10n.shiftReportUser, words.owner(shift)),
          field(l10n.shiftReportOpened, shiftMoment(shift.openedAt, language)),
          if (closedAt != null)
            field(l10n.shiftReportClosed, shiftMoment(closedAt, language)),
          if (closedBy.isNotEmpty && closedBy != (shift.userName ?? '').trim())
            field(l10n.shiftReportClosedBy, closedBy),
          if (shift.blindClose)
            Text(
              l10n.shiftReportBlind,
              style: style.small,
              textAlign: TextAlign.center,
            ),
          for (final cash in shift.cash) ...[
            style.rule,
            if (shift.cash.length > 1)
              Text(
                _currencyTitle(cash.currencyCode),
                style: style.bold,
                textAlign: TextAlign.center,
              ),
            for (final line in words.flow(cash.flow)) pair(line),
            for (final line in words.counted(cash)) pair(line),
            for (final line in words.denominations(cash))
              pair(line, small: true),
          ],
          if (total != null && shift.cash.length > 1) ...[
            style.rule,
            pair((
              label: l10n.shiftTotalDifference,
              value: words.difference(total, shift.baseCurrencyCode),
              strong: true,
            )),
          ],
          if (summary != null) ...[
            style.rule,
            for (final line in words.summary(summary, shift.baseCurrencyCode))
              pair(line),
          ],
          if (movements.isNotEmpty) ...[
            style.rule,
            Text(l10n.shiftReportMovements, style: style.bold),
            for (final move in movements) movement(move),
          ],
          if (adjustments.isNotEmpty) ...[
            style.rule,
            Text(l10n.shiftReportAdjustments, style: style.bold),
            for (final move in adjustments) movement(move),
            pair((
              label: l10n.shiftAdjustedDifference,
              value: words.totalDifference(shift) ?? '',
              strong: true,
            )),
          ],
          if (note.isNotEmpty) ...[
            style.rule,
            Text('${l10n.shiftNoteLabel}: $note'),
          ],
        ];
      },
    );
  }

  String _currencyTitle(String code) {
    final currency = currencies[code];
    if (currency == null) return code;
    final name = currency.nameFor(language).trim();
    return name.isEmpty ? code : name;
  }
}

/// A heading and its table as TWO pieces of the page's flow, never one
/// column around both: a table inside a column cannot break over pages, and
/// a long day's movements (eighty of them) never came out of the layout.
List<pw.Widget> a4Section(A4Kit kit, String title, pw.Widget child) => [
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10),
        child: kit.heading(title),
      ),
      child,
    ];

/// THE DRAWER ON AN A4 PAGE: one row per figure, one column per currency —
/// one shift's, or several shifts' added up (the Z report), where
/// [adjustments] are the corrections made since closing, per currency.
pw.Widget a4DrawerTable(
  A4Kit kit,
  ShiftWords words,
  List<ShiftCash> cash, {
  Map<String, int> adjustments = const {},
}) {
  final l10n = kit.l10n;
  int adjustment(ShiftCash line) => adjustments[line.currencyCode] ?? 0;
  final adjusted = cash.any((line) => adjustment(line) != 0);
  pw.Widget amount(int minor, String code, {bool bold = false}) => kit.cell(
        kit.amount(minor, code, withCurrency: false, size: 9, bold: bold),
      );
  pw.Widget words_(String value, {bool bold = false}) =>
      kit.cellText(value, bold: bold, align: A4Align.end);
  List<pw.Widget> row(
    String label,
    pw.Widget Function(ShiftCash line) cell, {
    bool bold = false,
  }) =>
      [
        kit.cellText(label, bold: bold),
        for (final line in cash) cell(line),
      ];
  bool any(int Function(CashFlow flow) of) =>
      cash.any((line) => of(line.flow) != 0);
  final closed = cash.any((line) => line.countedMinor != null);
  final drawerRows = [
    row(
      l10n.shiftOpeningCash,
      (line) => amount(line.flow.openingMinor, line.currencyCode),
    ),
    row(
      l10n.dailySummaryCashSales,
      (line) => amount(line.flow.salesMinor, line.currencyCode),
    ),
    if (any((f) => f.refundsMinor))
      row(
        l10n.dailySummaryCashRefunds,
        (line) => amount(-line.flow.refundsMinor, line.currencyCode),
      ),
    if (any((f) => f.paymentsMinor))
      row(
        l10n.dailySummaryCashPayments,
        (line) => amount(line.flow.paymentsMinor, line.currencyCode),
      ),
    if (any((f) => f.expensesMinor))
      row(
        l10n.dailySummaryCashExpenses,
        (line) => amount(-line.flow.expensesMinor, line.currencyCode),
      ),
    if (any((f) => f.suppliersMinor))
      row(
        l10n.shiftCashSuppliers,
        (line) => amount(-line.flow.suppliersMinor, line.currencyCode),
      ),
    if (any((f) => f.cashInMinor))
      row(
        l10n.shiftCashIn,
        (line) => amount(line.flow.cashInMinor, line.currencyCode),
      ),
    if (any((f) => f.cashOutMinor))
      row(
        l10n.shiftCashOut,
        (line) => amount(-line.flow.cashOutMinor, line.currencyCode),
      ),
    row(
      l10n.shiftExpected,
      (line) => amount(line.expectedMinor, line.currencyCode, bold: true),
      bold: true,
    ),
    if (closed) ...[
      row(
        l10n.shiftCounted,
        (line) => amount(line.countedMinor ?? 0, line.currencyCode),
      ),
      row(
        l10n.shiftDifference,
        (line) => words_(
          words.difference(line.differenceMinor ?? 0, line.currencyCode),
          bold: true,
        ),
        bold: true,
      ),
    ],
    if (adjusted) ...[
      row(
        l10n.shiftReportAdjustments,
        (line) => amount(adjustment(line), line.currencyCode),
      ),
      row(
        l10n.shiftAdjustedDifference,
        (line) => words_(
          words.difference(
            (line.differenceMinor ?? 0) + adjustment(line),
            line.currencyCode,
          ),
          bold: true,
        ),
        bold: true,
      ),
    ],
  ];
  return kit.table(
    [
      const A4Column('', flex: 3.2),
      for (final line in cash)
        A4Column(
          kit.money.label(line.currencyCode),
          flex: 2.4,
          align: A4Align.end,
        ),
    ],
    drawerRows,
    shadedLast: closed ? 1 : 0,
  );
}

/// The shift report on A4: the same figures as the strip, the currencies
/// side by side in one table.
pw.Document buildA4ShiftReport(
  Shift shift, {
  required A4Context context,
  required String language,
  bool copy = false,
}) {
  final kit = A4Kit(
    A4Context(
      settings: context.settings.copyWith(language: language),
      currencies: context.currencies,
      fonts: context.fonts,
    ),
  );
  final l10n = kit.l10n;
  final words = ShiftWords(l10n, language: language, money: kit.money.amount);
  final closedAt = shift.closedAt;
  final closedBy = shift.closedByName?.trim() ?? '';
  final summary = shift.summary;
  final baseCode = shift.baseCurrencyCode;
  final movements = [
    for (final move in shift.movements)
      if (move.kind != CashMovementKind.adjustment) move,
  ];
  final adjustments = shift.adjustments.toList();
  final total = shift.differenceBaseMinor;

  final drawer = a4DrawerTable(kit, words, shift.cash);

  // ---- The count by notes, when one was made. ----------------------------
  final counts = [
    for (final line in shift.cash)
      for (final note in words.denominations(line))
        [
          kit.cellText(note.label),
          kit.cellText(note.value, align: A4Align.end),
        ],
  ];

  pw.Widget moves(List<CashMovement> list) => kit.table(
        [
          A4Column(l10n.dateLabel, flex: 2.2),
          A4Column(l10n.reasonLabel, flex: 5),
          A4Column(l10n.amountLabel, flex: 2.4, align: A4Align.end),
        ],
        [
          for (final move in list)
            [
              kit.cellText(shiftMoment(move.createdAt, language)),
              kit.cellText('${words.movementKind(move.kind)} — ${move.reason}'),
              kit.cellText(words.movementAmount(move), align: A4Align.end),
            ],
        ],
      );
  List<pw.Widget> section(String title, pw.Widget child) =>
      a4Section(kit, title, child);

  return buildA4Document(
    kit,
    heading: l10n.shiftReportTitle,
    subheading: words.number(shift),
    meta: [
      A4Field(l10n.shiftReportOpened, shiftMoment(shift.openedAt, language)),
      if (closedAt != null)
        A4Field(l10n.shiftReportClosed, shiftMoment(closedAt, language)),
    ],
    party: [
      A4Field(l10n.shiftReportUser, words.owner(shift), bold: true),
      if (closedBy.isNotEmpty && closedBy != (shift.userName ?? '').trim())
        A4Field(l10n.shiftReportClosedBy, closedBy),
    ],
    copy: copy,
    signatures: false,
    body: [
      drawer,
      if (counts.isNotEmpty)
        ...section(
          l10n.shiftCountByNotes,
          kit.table(
            [
              A4Column(l10n.shiftCountByNotes, flex: 3),
              A4Column(l10n.amountLabel, flex: 2, align: A4Align.end),
            ],
            counts,
          ),
        ),
      if (movements.isNotEmpty)
        ...section(l10n.shiftReportMovements, moves(movements)),
      if (adjustments.isNotEmpty)
        ...section(l10n.shiftReportAdjustments, moves(adjustments)),
    ],
    totalsWidth: 290,
    notesTitle: l10n.shiftNoteLabel,
    notes: [if (shift.blindClose) l10n.shiftReportBlind, shift.note ?? ''],
    totals: [
      if (summary != null)
        for (final line in words.summary(summary, baseCode))
          kit.pair(line.label, kit.text(line.value)),
      if (total != null) ...[
        kit.rule(space: 2),
        kit.pair(
          l10n.shiftTotalDifference,
          kit.text(words.difference(total, baseCode), bold: true),
          bold: true,
        ),
        if (adjustments.isNotEmpty)
          kit.pair(
            l10n.shiftAdjustedDifference,
            kit.text(words.totalDifference(shift) ?? '', bold: true),
            bold: true,
          ),
      ],
    ],
  );
}

String _fileName(Shift shift) => 'shift-${shift.displayNo}';

String _caption(Shift shift, String language) {
  final l10n = lookupAppLocalizations(Locale(language));
  return '${l10n.shiftReportTitle} '
      '${localizeDigitShapes(shift.displayNo, language)}';
}

/// The shift report as a [LedgerPaper]: it goes through the one output
/// pipeline of the app — the receipt printer, a picture or a PDF of the
/// strip for the share sheet.
LedgerPaper shiftReportPaper(Shift shift, {required String language}) =>
    LedgerPaper(
      fileName: _fileName(shift),
      // In the app language whatever the invoice language is.
      caption: (_) => _caption(shift, language),
      build: (c, {padding, required copy}) => ShiftReportView(
        shift: shift,
        settings: c.settings,
        currencies: c.currencies,
        language: language,
        logo: c.logo,
        isCopy: copy,
        padding: padding ?? const EdgeInsets.symmetric(vertical: 8),
      ),
    );

/// The shift report as an A4 document for `A4Output` (the system print
/// dialog, Share PDF, Save). Offered beside the strip whenever the A4
/// feature is on: a Z-report has no "document format" setting of its own —
/// the cashier prints the strip at the till, the office prints the page.
A4Paper shiftReportA4Paper(Shift shift, {required String language}) => A4Paper(
      // Only names the family of the paper; the format setting is not asked
      // (see above).
      kind: DocumentKind.statement,
      fileName: _fileName(shift),
      caption: (_) => _caption(shift, language),
      build: (context, {required copy}) async => buildA4ShiftReport(
        shift,
        context: context,
        language: language,
        copy: copy,
      ),
    );
