/// THE A4 PAGE (wholesale, app version 1.1.0): the one layout every A4
/// document is set on — invoice, return, payment receipt, account statement.
///
/// Real text, laid out by the pdf package with the app's own Tajawal (see
/// lib/core/printing/pdf_fonts.dart), not a picture of the receipt: a
/// 150-line invoice is a few pages of a small file that any WiFi or USB
/// printer takes through Android's print dialog.
///
/// THE SAME RULES AS THE THERMAL PAPERS, in another shape: worded and laid
/// out in the INVOICE language (right to left in Arabic, left to right in
/// English — never the app's language), the shop name the license's, the
/// "trial version" line on a trial, the COPY / VOID / CANCELLED marks, the
/// payment QR where its settings put it, the contact numbers above or below.
///
/// DIRECTIONS. The pdf package shapes Arabic and runs its bidi pass only on
/// a text whose direction is right-to-left, and a Table cannot run right to
/// left at all. So:
/// - a text with no Arabic in it (a number, a date, a phone, a Latin name)
///   is always set left to right, exactly as typed;
/// - a text with Arabic in it is set right to left — on an English page a
///   mixed line is cut into its Arabic and Latin runs first, so "Ahmad
///   أحمد 0944" keeps the order it was typed in;
/// - an amount is two texts, the number and its currency, placed by the
///   page's direction, so no Arabic word beside it can reorder "5,000 SYP";
/// - table columns are handed over already reversed on an Arabic page
///   ([A4Kit.table]).
library;

import 'dart:ui' show Locale;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/money/money_format.dart';
import '../../core/printing/pdf_fonts.dart' show bidiPassSafe;
import '../../domain/models/currency.dart';
import '../../domain/models/invoice_extras.dart';
import '../../domain/models/invoice_settings.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/report/debt_report_pdf.dart' show ReportFonts;
import '../invoice/contact_lines.dart' show contactPhoneForPaper;
import '../invoice/invoice_text.dart';
import '../invoice/payment_qr.dart';
import '../invoice/legal_text.dart';

const PdfColor _ink = PdfColors.black;
const PdfColor _muted = PdfColor.fromInt(0xFF4A4F4D);
const PdfColor _rule = PdfColor.fromInt(0xFF8E9693);
const PdfColor _hair = PdfColor.fromInt(0xFFC4CAC7);
const PdfColor _shade = PdfColor.fromInt(0xFFECEFED);
const PdfColor _watermark = PdfColor.fromInt(0xFFE6E6E6);

/// Where a text or an amount sits in its box, by the page's direction.
enum A4Align { start, center, end }

/// Everything an A4 document needs besides its own data: the settings as
/// `invoiceRenderContextProvider` gives them (the license's shop name, the
/// trial line, the debt lines already dropped when the ledger is off), the
/// currency table and the fonts.
class A4Context {
  const A4Context({
    required this.settings,
    required this.currencies,
    required this.fonts,
  });

  final InvoiceSettings settings;
  final Map<String, Currency> currencies;
  final ReportFonts fonts;
}

/// One "label: value" line of a document's head.
class A4Field {
  const A4Field(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;
}

/// One column of a table, in reading order.
class A4Column {
  const A4Column(
    this.header, {
    this.flex = 1,
    this.fixed,
    this.align = A4Align.start,
  });

  final String header;
  final double flex;

  /// A fixed width in points instead of a share of the page.
  final double? fixed;
  final A4Align align;
}

bool _isRtlRune(int rune) =>
    (rune >= 0x0590 && rune <= 0x08FF) ||
    (rune >= 0xFB1D && rune <= 0xFDFF) ||
    (rune >= 0xFE70 && rune <= 0xFEFC);

/// [text] has Arabic (or Hebrew) letters in it.
bool a4HasRtl(String text) => text.runes.any(_isRtlRune);

bool _isBidiMark(int rune) =>
    rune == 0x200E ||
    rune == 0x200F ||
    (rune >= 0x202A && rune <= 0x202E) ||
    (rune >= 0x2066 && rune <= 0x2069);

// The isolates (LRI, RLI, FSI … PDI) our papers put around phone numbers,
// as the embeddings (LRE, RLE … PDF) the pdf package's bidi pass knows.
final _isolateToEmbedding = <int, int>{
  0x2066: 0x202A,
  0x2067: 0x202B,
  0x2068: 0x202A,
  0x2069: 0x202C,
};

final _glyphs = Expando<Set<int>>('a4 glyphs');

/// The characters [font] can draw; null when that cannot be told.
Set<int>? _glyphsOf(pw.Font font) {
  if (font is! pw.TtfFont) return null;
  return _glyphs[font] ??=
      TtfParser(font.data).charToGlyphIndexMap.keys.toSet();
}

/// The characters any of [fonts] can draw; null when that cannot be told
/// of one of them.
Set<int>? _glyphsOfAll(List<pw.Font> fonts) {
  final all = <int>{};
  for (final font in fonts) {
    final glyphs = _glyphsOf(font);
    if (glyphs == null) return null;
    all.addAll(glyphs);
  }
  return all;
}

/// The words, numbers and widgets of one A4 document: everything is worded
/// in the INVOICE language and placed by its direction.
class A4Kit {
  A4Kit(this.context)
      : s = context.settings,
        l10n = lookupAppLocalizations(Locale(context.settings.language)),
        rtl = context.settings.isRtl,
        money = InvoiceMoney(
          currencies: context.currencies,
          display: context.settings.currencyDisplay,
          locale: context.settings.language,
        ),
        // Both families: a Turkish letter Tajawal lacks is drawn by its
        // Latin companion, never dropped.
        _supported = _glyphsOfAll(
          context.fonts.allFor(context.settings.language),
        );

  final A4Context context;
  final InvoiceSettings s;
  final AppLocalizations l10n;
  final bool rtl;
  final InvoiceMoney money;
  final Set<int>? _supported;

  String get language => s.language;

  static const double bodySize = 9.5;
  static const double smallSize = 8;

  // ---- Text -------------------------------------------------------------

  /// [raw] as the page can draw it: the isolates turned into embeddings,
  /// whatever neither font has a glyph for (an emoji in the shop's header) left
  /// out — the pdf package would draw a crossed box in its place — and
  /// without the vowel-mark sequence its bidi pass crashes on
  /// ([bidiPassSafe]).
  String clean(String raw) {
    final supported = _supported;
    var changed = false;
    final out = <int>[];
    for (final rune in raw.runes) {
      final mapped = _isolateToEmbedding[rune];
      if (mapped != null) {
        out.add(mapped);
        changed = true;
      } else if (rune == 0x0A ||
          rune == 0x20 ||
          _isBidiMark(rune) ||
          supported == null ||
          supported.contains(rune)) {
        out.add(rune);
      } else if (rune == 0x09 || rune == 0xA0) {
        out.add(0x20);
        changed = true;
      } else {
        changed = true;
      }
    }
    return bidiPassSafe(changed ? String.fromCharCodes(out) : raw);
  }

  pw.TextStyle style({
    double size = bodySize,
    bool bold = false,
    PdfColor? color,
    double? letterSpacing,
  }) =>
      pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        fontFallback: context.fonts.fallbackFor(language, bold: bold),
        color: color ?? _ink,
        letterSpacing: letterSpacing,
        lineSpacing: 1.5,
      );

  pw.TextAlign _textAlign(A4Align align) => switch (align) {
        A4Align.start => rtl ? pw.TextAlign.right : pw.TextAlign.left,
        A4Align.end => rtl ? pw.TextAlign.left : pw.TextAlign.right,
        A4Align.center => pw.TextAlign.center,
      };

  pw.MainAxisAlignment _main(A4Align align) => switch (align) {
        A4Align.start => pw.MainAxisAlignment.start,
        A4Align.end => pw.MainAxisAlignment.end,
        A4Align.center => pw.MainAxisAlignment.center,
      };

  /// [child] at the [align] edge of the width it is given, as tall as
  /// itself (an Align without a height factor fills a page-high box).
  pw.Widget aligned(pw.Widget child, [A4Align align = A4Align.start]) =>
      pw.Align(
        alignment: switch (align) {
          A4Align.start => pw.AlignmentDirectional.centerStart,
          A4Align.end => pw.AlignmentDirectional.centerEnd,
          A4Align.center => pw.Alignment.center,
        },
        heightFactor: 1,
        child: child,
      );

  /// One piece of text set in its OWN direction: right to left when it has
  /// Arabic in it, left to right otherwise. For the parts of a line that
  /// must not be reordered by their neighbours ([atoms]).
  pw.Widget atom(
    String raw, {
    double size = bodySize,
    bool bold = false,
    PdfColor? color,
  }) {
    final value = clean(raw);
    return pw.Text(
      value,
      textDirection:
          a4HasRtl(value) ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      style: style(size: size, bold: bold, color: color),
    );
  }

  /// Separate pieces on one line, in reading order.
  pw.Widget atoms(
    List<pw.Widget> children, {
    A4Align align = A4Align.start,
    double gap = 3,
  }) =>
      pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        mainAxisAlignment: _main(align),
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) pw.SizedBox(width: gap),
            child,
          ],
        ],
      );

  /// A paragraph: free text of any mix, wrapped to the width it is given.
  pw.Widget text(
    String raw, {
    double size = bodySize,
    bool bold = false,
    PdfColor? color,
    A4Align align = A4Align.start,
    int? maxLines,
    double? letterSpacing,
    bool spanPages = false,
  }) {
    final value = clean(raw);
    final overflow = spanPages ? pw.TextOverflow.span : null;
    final textStyle = style(
      size: size,
      bold: bold,
      color: color,
      letterSpacing: letterSpacing,
    );
    final textAlign = _textAlign(align);
    if (!a4HasRtl(value)) {
      return pw.Text(
        value,
        textDirection: pw.TextDirection.ltr,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: textStyle,
      );
    }
    if (rtl) {
      return pw.Text(
        value,
        textDirection: pw.TextDirection.rtl,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: textStyle,
      );
    }
    // Arabic on an English page: every line cut into its runs.
    final lines = value.split('\n');
    final shown = maxLines == null || lines.length <= maxLines
        ? lines
        : lines.sublist(0, maxLines);
    if (shown.length == 1) {
      return _runsOnLtr(
        shown.single,
        textStyle,
        align,
        textAlign,
        overflow: overflow,
      );
    }
    return pw.Column(
      mainAxisSize: pw.MainAxisSize.min,
      crossAxisAlignment: switch (align) {
        A4Align.start => pw.CrossAxisAlignment.start,
        A4Align.end => pw.CrossAxisAlignment.end,
        A4Align.center => pw.CrossAxisAlignment.center,
      },
      children: [
        for (final line in shown)
          _runsOnLtr(line, textStyle, align, textAlign),
      ],
    );
  }

  /// One line with Arabic in it on a left-to-right page: its Arabic runs
  /// set right to left (shaped), the rest as typed, in the typed order.
  pw.Widget _runsOnLtr(
    String line,
    pw.TextStyle textStyle,
    A4Align align,
    pw.TextAlign textAlign, {
    pw.TextOverflow? overflow,
  }) {
    final runs = <({String text, bool rtl})>[];
    final current = StringBuffer();
    bool? currentRtl;
    for (final word in line.split(' ')) {
      if (word.isEmpty) continue;
      final hasLetters = word.runes.any(
        (r) =>
            _isRtlRune(r) ||
            (r >= 0x30 && r <= 0x39) ||
            (r >= 0x41 && r <= 0x5A) ||
            (r >= 0x61 && r <= 0x7A) ||
            (r >= 0xC0 && r <= 0x24F),
      );
      // A word of punctuation only ("-", "/") stays with what is before it.
      final wordRtl = hasLetters ? a4HasRtl(word) : (currentRtl ?? false);
      if (currentRtl != null && wordRtl != currentRtl) {
        runs.add((text: current.toString(), rtl: currentRtl));
        current.clear();
      }
      if (current.isNotEmpty) current.write(' ');
      current.write(word);
      currentRtl = wordRtl;
    }
    if (current.isNotEmpty) {
      runs.add((text: current.toString(), rtl: currentRtl ?? false));
    }
    pw.Widget run(({String text, bool rtl}) r, {pw.TextAlign? align}) =>
        pw.Text(
          r.text,
          textDirection: r.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          textAlign: align,
          // Only a line that is one run can be cut over two pages.
          overflow: align == null ? null : overflow,
          style: textStyle,
        );
    if (runs.isEmpty) return pw.SizedBox();
    if (runs.length == 1) return run(runs.single, align: textAlign);
    return pw.Wrap(
      alignment: switch (align) {
        A4Align.start => pw.WrapAlignment.start,
        A4Align.end => pw.WrapAlignment.end,
        A4Align.center => pw.WrapAlignment.center,
      },
      spacing: textStyle.fontSize! * 0.3,
      children: [for (final r in runs) run(r)],
    );
  }

  /// Free text the shop typed (header, footer, notes): a phone number typed
  /// in groups keeps its order beside Arabic.
  pw.Widget freeText(
    String raw, {
    double size = bodySize,
    bool bold = false,
    PdfColor? color,
    A4Align align = A4Align.start,
    int? maxLines,
    bool spanPages = false,
  }) =>
      text(
        isolateSpacedNumbers(raw.trim()),
        size: size,
        bold: bold,
        color: color,
        align: align,
        maxLines: maxLines,
        spanPages: spanPages,
      );

  // ---- Numbers ----------------------------------------------------------

  String digits(Object value) => localizeDigits('$value', language);

  String dateTime(DateTime moment) =>
      formatInvoiceDateTime(moment, locale: language);

  String date(DateTime moment) =>
      formatInvoiceDate(moment.toLocal(), locale: language);

  /// An amount: the number and, with [withCurrency], the currency after it
  /// — two texts, so neither can be reordered by the other.
  pw.Widget amount(
    int minor,
    String code, {
    bool withCurrency = true,
    double size = bodySize,
    bool bold = false,
    A4Align align = A4Align.end,
  }) =>
      atoms(
        [
          atom(
            money.amount(minor, code, withCurrency: false),
            size: size,
            bold: bold,
          ),
          if (withCurrency) atom(money.label(code), size: size, bold: bold),
        ],
        align: align,
        gap: size * 0.3,
      );

  /// A balance in words: "عليه 5,000 ل.س" / "owes 5,000 SYP"; the bare
  /// amount when nothing is owed either way.
  pw.Widget balance(
    int baseMinor,
    String code, {
    double size = bodySize,
    bool bold = false,
    bool withCurrency = true,
    A4Align align = A4Align.end,
  }) =>
      atoms(
        [
          if (baseMinor != 0)
            atom(
              baseMinor > 0 ? l10n.paperOwes : l10n.paperCredit,
              size: size,
              bold: bold,
            ),
          atom(
            money.amount(baseMinor.abs(), code, withCurrency: false),
            size: size,
            bold: bold,
          ),
          if (withCurrency) atom(money.label(code), size: size, bold: bold),
        ],
        align: align,
        gap: size * 0.3,
      );

  /// "1 USD = 13,000 SYP", every part its own text.
  pw.Widget rateLine(String code, String rateText, String baseCode) => atoms(
        [
          atom(digits(1), size: smallSize, color: _muted),
          atom(money.label(code), size: smallSize, color: _muted),
          atom('=', size: smallSize, color: _muted),
          atom(rateText, size: smallSize, color: _muted),
          atom(money.label(baseCode), size: smallSize, color: _muted),
        ],
        align: A4Align.end,
        gap: 2.5,
      );

  // ---- Lines and boxes --------------------------------------------------

  /// "Label ........ value": the label at the start, the value at the end.
  pw.Widget pair(
    String label,
    pw.Widget value, {
    bool bold = false,
    double size = bodySize,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            text(label, size: size, bold: bold),
            pw.SizedBox(width: 10),
            pw.Expanded(child: aligned(value, A4Align.end)),
          ],
        ),
      );

  /// "Label: value", the value right after its label and wrapping under
  /// itself (an address).
  pw.Widget field(A4Field f) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            text('${f.label}:', color: _muted),
            pw.SizedBox(width: 5),
            pw.Expanded(child: text(f.value, bold: f.bold)),
          ],
        ),
      );

  pw.Widget rule({double space = 4, PdfColor color = _hair}) => pw.Container(
        margin: pw.EdgeInsets.symmetric(vertical: space),
        height: 0.6,
        color: color,
      );

  pw.Widget box(pw.Widget child, {bool shaded = false}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: pw.BoxDecoration(
          color: shaded ? _shade : null,
          border: pw.Border.all(color: _rule, width: 0.6),
        ),
        child: child,
      );

  /// A section heading over a block ("Notes", "Card codes").
  pw.Widget heading(String label) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: aligned(text(label, bold: true, color: _muted)),
      );

  // ---- Tables -----------------------------------------------------------

  List<T> _ordered<T>(List<T> cells) => rtl ? cells.reversed.toList() : cells;

  /// A table cell holding [child].
  pw.Widget cell(pw.Widget child) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: child,
      );

  pw.Widget cellText(
    String value, {
    A4Align align = A4Align.start,
    bool bold = false,
    double size = 9,
    PdfColor? color,
    int? maxLines,
  }) =>
      cell(
        text(
          value,
          size: size,
          bold: bold,
          color: color,
          align: align,
          maxLines: maxLines,
        ),
      );

  /// A table that runs over as many pages as it needs, its header row
  /// repeated on each. [rows] hold one widget per column, in READING order:
  /// the columns are reversed here on an Arabic page. [shadedLast] rows at the
  /// end are shaded (totals).
  pw.Widget table(
    List<A4Column> columns,
    List<List<pw.Widget>> rows, {
    int shadedLast = 0,
  }) {
    final ordered = _ordered(columns);
    return pw.Table(
      border: const pw.TableBorder(
        top: pw.BorderSide(color: _rule, width: 0.6),
        bottom: pw.BorderSide(color: _rule, width: 0.6),
        left: pw.BorderSide(color: _rule, width: 0.6),
        right: pw.BorderSide(color: _rule, width: 0.6),
        horizontalInside: pw.BorderSide(color: _hair, width: 0.4),
        verticalInside: pw.BorderSide(color: _hair, width: 0.4),
      ),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      columnWidths: {
        for (final (i, column) in ordered.indexed)
          i: column.fixed != null
              ? pw.FixedColumnWidth(column.fixed!)
              : pw.FlexColumnWidth(column.flex),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _shade),
          children: _ordered([
            for (final column in columns)
              cellText(column.header, bold: true, align: column.align),
          ]),
        ),
        for (final (index, row) in rows.indexed)
          pw.TableRow(
            decoration: index >= rows.length - shadedLast
                ? const pw.BoxDecoration(color: _shade)
                : null,
            children: _ordered(row),
          ),
      ],
    );
  }

  // ---- The parts every document shares ----------------------------------

  /// The boxed mark across the top: COPY (one line) or, [heavy], VOID /
  /// CANCELLED (a double box, larger) — told apart at a glance, as on the
  /// thermal paper.
  pw.Widget mark(String label, {bool heavy = false}) {
    // Letter-spacing would pull joined Arabic letters apart.
    final spaced = !a4HasRtl(label);
    final inner = pw.Container(
      padding: pw.EdgeInsets.symmetric(
        horizontal: heavy ? 18 : 14,
        vertical: heavy ? 3 : 2,
      ),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _ink, width: heavy ? 0.9 : 1.1),
      ),
      child: text(
        label,
        size: heavy ? 15 : 11,
        bold: true,
        letterSpacing: spaced ? (heavy ? 4 : 2.5) : null,
      ),
    );
    if (!heavy) return inner;
    return pw.Container(
      padding: const pw.EdgeInsets.all(1.8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _ink, width: 2),
      ),
      child: inner,
    );
  }

  pw.Widget _contactLines(List<InvoiceContact> contacts, {double size = 9}) =>
      pw.Wrap(
        alignment: pw.WrapAlignment.center,
        spacing: 14,
        runSpacing: 1,
        children: [
          for (final contact in contacts)
            atoms(
              [
                if (contact.name.trim().isNotEmpty)
                  atom('${contact.name.trim()}:', size: size),
                // A phone number reads left to right in both languages.
                atom(contactPhoneForPaper(contact.phone, language), size: size),
              ],
              gap: 3,
            ),
        ],
      );

  /// The shop's payment QR with its two lines, the code drawn as vector
  /// squares: sharp at any printer resolution.
  pw.Widget paymentQr({double side = 96}) {
    final caption = (s.paymentQrCaption ?? l10n.paymentQrDefaultCaption).trim();
    final note = s.paymentQrNote.trim();
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        _qrSymbol(side),
        pw.SizedBox(width: 12),
        pw.Expanded(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (caption.isNotEmpty) freeText(caption, size: 11, bold: true),
              if (note.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 3),
                  child: freeText(note),
                ),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget _qrSymbol(double side) {
    final matrix = paymentQrMatrix(s.paymentQrText);
    final bitmap = s.paymentQrPicture?.bitmap;
    if (matrix == null && bitmap == null) return pw.SizedBox();
    final n = matrix?.moduleCount ?? bitmap!.side;
    // A picture has no known module grid: a white margin stands in for
    // the quiet zone, as on the thermal paper.
    final quiet =
        matrix != null ? paymentQrQuietModules.toDouble() : n * 0.12;
    bool dark(int row, int col) =>
        matrix != null ? matrix.isDark(row, col) : bitmap!.isBlack(col, row);
    return pw.CustomPaint(
      size: PdfPoint(side, side),
      painter: (canvas, size) {
        final d = size.x / (n + 2 * quiet);
        // A hair of overlap: no white seams between neighbouring modules.
        const overlap = 0.04;
        canvas.setFillColor(PdfColors.white);
        canvas.drawRect(0, 0, size.x, size.y);
        canvas.fillPath();
        canvas.setFillColor(_ink);
        for (var row = 0; row < n; row++) {
          var col = 0;
          while (col < n) {
            if (!dark(row, col)) {
              col++;
              continue;
            }
            final start = col;
            while (col < n && dark(row, col)) {
              col++;
            }
            // PDF y runs upwards: row 0 is the top of the code.
            canvas.drawRect(
              (start + quiet) * d,
              size.y - (row + quiet + 1) * d - overlap,
              (col - start) * d + overlap,
              d + overlap,
            );
          }
        }
        canvas.fillPath();
      },
    );
  }

  /// "Received by" and "Seller" — or the two [labels] of a paper that names
  /// its own — each over a line to sign on.
  pw.Widget signatureLines([(String, String)? labels]) {
    pw.Widget line(String label) => pw.Expanded(
          child: pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.SizedBox(height: 30),
              pw.Container(height: 0.7, color: _ink),
              pw.SizedBox(height: 3),
              aligned(text(label, bold: true), A4Align.center),
            ],
          ),
        );
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        line(labels?.$1 ?? l10n.a4ReceivedBy),
        pw.SizedBox(width: 90),
        line(labels?.$2 ?? l10n.a4Seller),
      ],
    );
  }

  /// Notes at the start (under [notesTitle], "Notes" unless given), the
  /// totals in a box at the end — one row, never split over two pages (so
  /// only notes short enough for that: see [buildA4Document]).
  pw.Widget totalsRow({
    required List<pw.Widget> totals,
    List<String> notes = const [],
    String? notesTitle,
    double totalsWidth = 236,
  }) {
    final lines = [
      for (final note in notes)
        if (note.trim().isNotEmpty) note.trim(),
    ];
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: lines.isEmpty
              ? pw.SizedBox()
              : pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    heading(notesTitle ?? l10n.notesLabel),
                    for (final line in lines)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(bottom: 3),
                        child: freeText(line, size: 9),
                      ),
                  ],
                ),
        ),
        pw.SizedBox(width: 18),
        pw.SizedBox(
          width: totalsWidth,
          child: box(
            pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: totals,
            ),
          ),
        ),
      ],
    );
  }
}

/// Lays an A4 document out: the shop's letterhead and the marks on top of
/// every page (in full on the first, one line after it), [heading] with its
/// [meta] lines beside the [party] block, then [body] (the table), the
/// [totals] box with the [notes] beside it, the payment QR, the signature
/// lines, then [after] — and under every page the footer with "Page x of y".
///
/// THE CLOSE OF THE DOCUMENT STAYS TOGETHER: the totals, the payment QR and
/// the signature lines are never split over two pages — a last page holding
/// two signature lines and nothing to sign for would be worthless. Only
/// notes too long to sit beside the totals (a page of terms) are set under
/// them at full width, where they may run over pages; the signature lines
/// then come after them, as they do after [after].
///
/// [signedBy]: who signs a paper that is made to be signed (a transfer) —
/// there whatever the shop chose for its invoices.
///
/// Synchronous on purpose: nothing here needs locale data to be loaded (the
/// dates are numeric), so it can be built anywhere.
pw.Document buildA4Document(
  A4Kit kit, {
  required String heading,
  String? subheading,
  List<A4Field> meta = const [],
  List<A4Field> party = const [],
  List<pw.Widget> body = const [],
  List<pw.Widget> totals = const [],
  double totalsWidth = 236,
  List<String> notes = const [],
  String? notesTitle,
  List<pw.Widget> after = const [],
  bool copy = false,
  bool archived = false,
  bool voided = false,
  bool cancelled = false,
  bool paymentQr = false,
  bool signatures = true,
  (String, String)? signedBy,
  bool legalFooter = false,
}) {
  final s = kit.s;
  final l10n = kit.l10n;
  // LEGAL & TAX (app 1.1.1): the shop's tax identity in the letterhead and,
  // with [legalFooter], the legal footer line under every page.
  final identity = legalIdentityLines(s, l10n);
  final legalLine = legalFooter ? legalFooterLine(s, l10n) : '';
  final shopName = s.shopName.trim();
  final headerText = s.headerText.trim();
  final footerText = s.footerText.trim();
  final contacts = s.printedContacts;
  final contactsOnTop =
      contacts.isNotEmpty && s.contactsPosition == ContactsPosition.header;
  final contactsAtFoot =
      contacts.isNotEmpty && s.contactsPosition == ContactsPosition.footer;

  pw.ImageProvider? logo;
  final logoBytes = s.logoPng;
  if (logoBytes != null && logoBytes.isNotEmpty) {
    try {
      logo = pw.MemoryImage(logoBytes);
    } on Exception {
      // A stored logo that cannot be read prints nothing, as on the paper.
      logo = null;
    }
  }

  final marks = [
    if (voided) kit.mark(l10n.invoiceVoidMark, heavy: true),
    if (cancelled) kit.mark(l10n.receiptReversedMark, heavy: true),
    // Out of an archive file (app 1.2.0): said before "COPY".
    if (archived) kit.mark(l10n.archiveFilePaperMark),
    if (copy) kit.mark(l10n.invoiceCopyMark),
    // DEMO MODE: a document of the demo shop says so.
    if (s.demoNotice) kit.mark(l10n.demoPaperMark),
  ];
  pw.Widget marksRow() => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            for (final (index, mark) in marks.indexed) ...[
              if (index > 0) pw.SizedBox(width: 12),
              mark,
            ],
          ],
        ),
      );

  final hasLetterhead = logo != null ||
      shopName.isNotEmpty ||
      headerText.isNotEmpty ||
      identity.isNotEmpty ||
      contactsOnTop;

  pw.Widget firstHeader() => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (marks.isNotEmpty) marksRow(),
          if (hasLetterhead)
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logo != null) ...[
                  pw.SizedBox(
                    width: 64,
                    height: 54,
                    child: pw.Image(logo, fit: pw.BoxFit.contain),
                  ),
                  pw.SizedBox(width: 12),
                ],
                pw.Expanded(
                  child: pw.Column(
                    mainAxisSize: pw.MainAxisSize.min,
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      if (shopName.isNotEmpty)
                        kit.text(
                          shopName,
                          size: 17,
                          bold: true,
                          align: A4Align.center,
                        ),
                      if (headerText.isNotEmpty)
                        kit.freeText(
                          headerText,
                          align: A4Align.center,
                          maxLines: 6,
                        ),
                      for (final (label, value) in identity)
                        if (label.isEmpty)
                          kit.freeText(
                            value,
                            size: A4Kit.smallSize,
                            align: A4Align.center,
                            maxLines: 3,
                          )
                        else
                          kit.atoms(
                            [
                              kit.atom('$label:', size: A4Kit.smallSize),
                              kit.atom(value, size: A4Kit.smallSize),
                            ],
                            align: A4Align.center,
                          ),
                      if (contactsOnTop)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 1),
                          child: kit._contactLines(contacts),
                        ),
                    ],
                  ),
                ),
                // The same width at the other edge keeps the name centred
                // on the page, not on what the logo leaves.
                if (logo != null) pw.SizedBox(width: 76),
              ],
            ),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 6, bottom: 10),
            height: 1,
            color: _ink,
          ),
        ],
      );

  pw.Widget laterHeader() => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (marks.isNotEmpty) marksRow(),
          pw.Row(
            children: [
              if (shopName.isNotEmpty)
                kit.text(shopName, size: 10, bold: true, maxLines: 1),
              pw.Expanded(
                child: kit.aligned(
                  kit.text(heading, size: 9, color: _muted, maxLines: 1),
                  A4Align.end,
                ),
              ),
            ],
          ),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 4, bottom: 8),
            height: 0.6,
            color: _rule,
          ),
        ],
      );

  pw.Widget footer(pw.Context context) => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 8, bottom: 4),
            height: 0.6,
            color: _rule,
          ),
          if (contactsAtFoot)
            kit._contactLines(contacts, size: A4Kit.smallSize),
          if (footerText.isNotEmpty)
            kit.freeText(
              footerText,
              size: A4Kit.smallSize,
              align: A4Align.center,
              maxLines: 4,
            ),
          if (legalLine.isNotEmpty)
            kit.text(
              legalLine,
              size: A4Kit.smallSize,
              bold: true,
              align: A4Align.center,
              maxLines: 3,
            ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Row(
              children: [
                // DEMO MODE: a document of the demo shop says so, on every
                // page.
                if (s.demoNotice)
                  kit.text(
                    l10n.demoPaperLine,
                    size: A4Kit.smallSize,
                    color: _muted,
                  )
                // A document made on the trial says so, on every page.
                else if (s.trialNotice)
                  kit.text(
                    l10n.invoiceTrialLine,
                    size: A4Kit.smallSize,
                    color: _muted,
                  )
                else if (s.showPoweredBy)
                  kit.text(
                    l10n.poweredByFooter,
                    size: A4Kit.smallSize,
                    color: _muted,
                  ),
                pw.Expanded(
                  child: kit.aligned(
                    kit.text(
                      l10n.reportPageOf(
                        kit.digits(context.pageNumber),
                        kit.digits(context.pagesCount),
                      ),
                      size: A4Kit.smallSize,
                      color: _muted,
                    ),
                    A4Align.end,
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  // The head of the document: who it is for at the start, what it is at
  // the end.
  final headBlock = pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        flex: 11,
        child: party.isEmpty
            ? pw.SizedBox()
            : kit.box(
                pw.Column(
                  mainAxisSize: pw.MainAxisSize.min,
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [for (final f in party) kit.field(f)],
                ),
              ),
      ),
      pw.SizedBox(width: 16),
      pw.Expanded(
        flex: 9,
        child: kit.box(
          shaded: true,
          pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              kit.text(heading, size: 14, bold: true),
              if (subheading != null && subheading.isNotEmpty)
                kit.text(subheading, size: 10),
              if (meta.isNotEmpty) pw.SizedBox(height: 3),
              for (final f in meta) kit.field(f),
            ],
          ),
        ),
      ),
    ],
  );

  final noteLines = [
    for (final note in notes)
      if (note.trim().isNotEmpty) note.trim(),
  ];
  // Beside the totals while they are short: about ten lines of the narrow
  // column (a line break counts as a line).
  final longNotes = noteLines.fold<int>(
        0,
        (sum, note) => sum + note.length + 50 * '\n'.allMatches(note).length,
      ) >
      500;
  final withQr = paymentQr && s.hasPaymentQr;
  final withSignatures =
      signedBy != null || (signatures && s.a4SignatureLines);
  final signaturesInClosing = withSignatures && !longNotes && after.isEmpty;
  final closing = <pw.Widget>[
    if (totals.isNotEmpty)
      kit.totalsRow(
        totals: totals,
        notes: longNotes ? const [] : noteLines,
        notesTitle: notesTitle,
        totalsWidth: totalsWidth,
      ),
    if (withQr) ...[
      if (totals.isNotEmpty) pw.SizedBox(height: 12),
      kit.paymentQr(),
    ],
    if (signaturesInClosing) ...[
      pw.SizedBox(height: 18),
      kit.signatureLines(signedBy),
    ],
  ];

  final watermark = voided
      ? l10n.invoiceVoidMark
      : cancelled
          ? l10n.receiptReversedMark
          : null;

  final doc = pw.Document(
    title: shopName.isEmpty ? heading : '$shopName — $heading',
    creator: 'Souqi',
    author: shopName.isEmpty ? null : shopName,
  );
  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(34, 28, 34, 24),
        textDirection: kit.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        theme: kit.context.fonts.themeFor(kit.language),
        // A voided invoice says so across every page: a page pulled out of
        // a long invoice still cannot pass for a sale.
        buildBackground: watermark == null
            ? null
            : (context) => pw.FullPage(
                  ignoreMargins: false,
                  child: pw.Padding(
                    padding: const pw.EdgeInsets.all(60),
                    child: pw.Watermark.text(
                      kit.clean(watermark),
                      style: pw.TextStyle(
                        color: _watermark,
                        fontWeight: pw.FontWeight.bold,
                        fontFallback: kit.context.fonts
                            .fallbackFor(kit.language, bold: true),
                      ),
                    ),
                  ),
                ),
      ),
      // A debug-build guard against runaway layouts; a long statement
      // legitimately needs many pages.
      maxPages: 100000,
      header: (context) =>
          context.pageNumber == 1 ? firstHeader() : laterHeader(),
      footer: footer,
      build: (context) => [
        headBlock,
        pw.SizedBox(height: 10),
        ...body,
        if (closing.isNotEmpty) ...[
          if (body.isNotEmpty) pw.SizedBox(height: 10),
          pw.Inseparable(
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: closing,
            ),
          ),
        ],
        if (longNotes) ...[
          pw.SizedBox(height: 10),
          kit.heading(notesTitle ?? l10n.notesLabel),
          // One paragraph a child, the text itself (not wrapped in a
          // padding, which could not be cut): each may run on to the next
          // page.
          for (final note in noteLines)
            for (final paragraph in note.split('\n'))
              if (paragraph.trim().isNotEmpty) ...[
                kit.freeText(paragraph, size: 9, spanPages: true),
                pw.SizedBox(height: 3),
              ],
        ],
        ...after,
        if (withSignatures && !signaturesInClosing) ...[
          pw.SizedBox(height: 18),
          kit.signatureLines(signedBy),
        ],
      ],
    ),
  );
  return doc;
}
