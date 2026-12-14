/// The "Table" items layout (setting `invoice_items_layout` = `table`):
/// Item | Qty | Price | Total, with a header row and lines.
///
/// Ported from the 1.0.x hotfix line (1.0.3+4, commit 7e7dbcc), where it
/// was first built; main draws it on the two thermal papers that carry item
/// lines: the invoice ([InvoiceView] — also when voided, an archive reprint,
/// the shared image and PDF, every on-screen view) and the return
/// ([ReturnView]). A4 is not drawn from here: it is always a table of its
/// own (lib/features/a4/).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_settings.dart';
import 'invoice_text.dart';
import 'invoice_view.dart' show PaperPair;

const _ink = Color(0xFF000000);

/// The column texts of one table.
class ItemsTableHeaders {
  const ItemsTableHeaders({
    required this.item,
    required this.qty,
    required this.price,
    required this.total,
  });

  final String item;
  final String qty;
  final String price;

  /// "Total" on an invoice, "Refund" on a return.
  final String total;
}

/// One row: the item's name and code as the paper keeps them, and the texts
/// of its numbers — the list layout's own ([describeInvoiceLine]).
class ItemsTableRow {
  const ItemsTableRow({required this.name, this.code, required this.text});

  /// A sold line: its name and code snapshot.
  ItemsTableRow.ofItem(InvoiceItem item, this.text)
      : name = item.productName,
        code = item.productCode;

  final String name;
  final String? code;
  final InvoiceLineText text;
}

/// What a row of the table looks like (app 1.4.5). The numbers are never
/// printed smaller than [itemsTableMinNumberFont]; when the columns cannot
/// hold them at that size the ROW changes, not the digits.
enum ItemsTableForm {
  /// Item | Qty | Price | Total side by side — the table 1.4.4 printed,
  /// and still what is printed wherever the numbers fit it.
  columns,

  /// The item's name on a line of its own across the table, its numbers on
  /// the line under it in their columns (Qty … Price … Total), with the
  /// whole width to themselves.
  stacked,

  /// The name, then every number on a line of its own beside its label
  /// ("Total: 29,629,629,630"), as [PaperPair] lays a long amount out —
  /// for amounts that do not fit one line even at the smallest size.
  pairs,
}

/// How the table's width is shared out — worked out by [planItemsTable] for
/// the width the paper is laid out at, BEFORE anything is drawn, so that
/// no number is ever cut or broken.
///
/// Widths are of the cells' CONTENT, in dots; every column also takes
/// [ItemsTablePlan.chrome] for its padding and its share of the lines.
class ItemsTablePlan {
  const ItemsTablePlan({
    required this.nameWidth,
    required this.numberWidths,
    required this.numberScale,
    required this.numbersWrap,
    required this.chrome,
    this.form = ItemsTableForm.columns,
    this.gap = 0,
  });

  /// The item column: everything the number columns leave. In the other
  /// two forms the name has the whole table to itself.
  final double nameWidth;

  /// Qty, [Price,] Total — in that order. (Not used by
  /// [ItemsTableForm.pairs].)
  final List<double> numberWidths;

  /// 1, or less when the numbers would not fit even wrapped: their font
  /// (and their headers') is made smaller rather than cut — never below
  /// [itemsTableMinNumberFont].
  final double numberScale;

  /// The number cells may break between a number and its unit or currency
  /// ("2.5" / "kg"), never inside the number.
  final bool numbersWrap;

  /// Padding and lines of one column.
  final double chrome;

  /// The row's layout.
  final ItemsTableForm form;

  /// [ItemsTableForm.stacked]: the least space between two numbers of a
  /// line.
  final double gap;

  /// The width the table takes: always the width it was planned for.
  double get width => switch (form) {
        ItemsTableForm.columns => nameWidth +
            numberWidths.fold<double>(0, (a, b) => a + b) +
            chrome * (numberWidths.length + 1),
        ItemsTableForm.stacked || ItemsTableForm.pairs => nameWidth + chrome,
      };
}

/// The smallest share of the table the item column keeps before the number
/// columns are allowed to wrap, and then to get smaller. It never gets
/// narrower than its own header, nor than the longest word of an item name
/// — up to [itemsTableMaxNameWordFraction] of the table: a longer word is
/// broken where the cell ends.
const double itemsTableMinNameFraction = 0.3;
const double itemsTableMaxNameWordFraction = 0.5;

/// Line thickness, padding and the row padding of the table at [base] (the
/// paper's base font size, in dots).
double itemsTableLine(double base) => base >= 28 ? 3 : 2;
double itemsTablePad(double base) => (base * 0.25).roundToDouble();
double itemsTableRowPad(double base) => (base * 0.12).roundToDouble();

/// The least space between two numbers that share a line of a stacked row.
double itemsTableGap(double base) => (base * 0.4).roundToDouble();

/// On narrow paper a number of the table is never printed at less than
/// this share of the paper's base font size…
const double itemsTableMinNumberShare = 0.5;

/// …and NARROW is a table less than this many dots wide: 58 mm paper (384
/// dots; 340 in its shared image). 80 mm paper (512 dots; 468 in its shared
/// image) is not: its four columns hold the numbers — at the largest font,
/// with amounts far beyond any real invoice, they were measured at 14.9
/// dots at the least — and it prints exactly what 1.4.4 printed.
const double itemsTableNarrowPaper = 448;

/// THE SMALLEST A NUMBER OF THE TABLE IS PRINTED (app 1.4.5), as a font
/// size in dots, in a table [width] dots wide: never less than the
/// smallest font size the invoice settings offer ([minFont], 14) — and on
/// narrow paper ([itemsTableNarrowPaper]) never less than half the paper's
/// base font size.
///
/// Measured through the printer pipeline (203 dpi, after the 1-bit cut)
/// with the papers' own fonts:
///   * 14 dots — digits 9 dots (Tajawal) to 11 dots (Barlow) tall,
///     1.1–1.4 mm, a third of their strokes one dot wide. The size a shop
///     gets for the WHOLE receipt at the smallest setting, and where 1.4.4
///     stopped before its last step.
///   * 20 dots (base 40, the largest, on 58 mm) — digits 13–15 dots tall,
///     1.6–1.9 mm, every stroke two dots wide: the size of a receipt
///     printer's own small font, and close to the default receipt text
///     (22).
/// Up to base 28 this is the floor 1.4.4 had on every paper, so whatever
/// fitted there prints exactly as before. What 1.4.4 did below it — shrink
/// without end (9.9 dots beside 40-dot names on 58 mm) — is gone: the row
/// changes instead ([ItemsTableForm]).
double itemsTableMinNumberFont(
  double base, {
  required double width,
  double minFont = InvoiceSettings.minFontSize + 0.0,
}) =>
    math.min(
      base,
      width < itemsTableNarrowPaper
          ? math.max(minFont, base * itemsTableMinNumberShare)
          : minFont,
    );

TextPainter _painter(String text, TextStyle style, TextDirection direction) =>
    TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
    )..layout();

/// Shares out [width] between the item column and the number columns.
///
/// 1. Every number on one line at full size, when that leaves the item
///    column at least [itemsTableMinNameFraction] of the width.
/// 2. Otherwise the number cells may wrap between a number and its unit or
///    currency — as few as possible, the rest stay on one line.
/// 3. Otherwise the item column gives up its share and keeps only what it
///    cannot do without: its header and its widest word.
/// 4. Otherwise the numbers (and their headers) are drawn smaller, down to
///    [itemsTableMinNumberFont] and no further.
/// 5. Otherwise — only where the smallest size is the 14 dots 1.4.4 held
///    to: 80 mm, and 58 mm up to font 28 — the item column keeps only its
///    header's width (a long word of a name breaks where the cell ends)
///    and the numbers are drawn smaller, again down to that size and no
///    further.
/// 6. Otherwise the ROW changes ([ItemsTableForm.stacked]): the name takes
///    a line of its own across the table and the numbers the line under
///    it, in their columns — on one line at full size, else wrapped between
///    a number and its unit, else smaller, down to the same smallest size.
/// 7. Otherwise ([ItemsTableForm.pairs]) every number takes a line of its
///    own beside its label, at full size.
///
/// A number is never cut and never broken, and never printed smaller than
/// [itemsTableMinNumberFont] — but for one that is wider than the whole
/// paper at that size, which [PaperPair] fits to the paper's width.
///
/// Steps 1–5 are the table of 1.4.4, step for step: on 80 mm, and on 58 mm
/// up to font 28, whatever it printed with its numbers at 14 dots or more
/// is printed exactly as before. (Its step 5 had no smallest size: the
/// numbers got as small as it took — 10-dot digits beside 40-dot names at
/// the largest font on 58 mm.)
///
/// [columns] holds, per number column, its cells, [headers] its header;
/// [styles] the style of each column's cells (headers use [headerStyle]).
/// [nameHeader] is the item column's header; [nameWord] the widest word of
/// an item name (with its code, when codes are printed), in dots.
ItemsTablePlan planItemsTable({
  required double width,
  required double base,
  required List<List<String>> columns,
  required List<String> headers,
  required List<TextStyle> styles,
  required TextStyle headerStyle,
  required TextDirection direction,
  String nameHeader = '',
  double nameWord = 0,
  double minNumberFont = InvoiceSettings.minFontSize + 0.0,
}) {
  assert(columns.length == headers.length && columns.length == styles.length);
  final chrome = 2 * (itemsTablePad(base) + itemsTableLine(base));
  final available = width - chrome * (columns.length + 1);
  final header = _painter(nameHeader, headerStyle, direction);
  final nameHeaderWidth = header.maxIntrinsicWidth.ceilToDouble() + 1;
  final hardMinName = math.max(
    nameHeaderWidth,
    math.min(nameWord.ceilToDouble() + 1, width * itemsTableMaxNameWordFraction),
  );
  final minName = math.max(width * itemsTableMinNameFraction, hardMinName);
  header.dispose();

  // Content widths at a font scale: (one line, wrapped), rounded up with a
  // dot to spare so the text never finds itself a hair too narrow.
  ({List<double> natural, List<double> tight}) measure(double scale) {
    final natural = <double>[];
    final tight = <double>[];
    for (var c = 0; c < columns.length; c++) {
      var wide = 0.0;
      var narrow = 0.0;
      void take(String text, TextStyle style) {
        final scaled = style.copyWith(fontSize: style.fontSize! * scale);
        final p = _painter(text, scaled, direction);
        wide = math.max(wide, p.maxIntrinsicWidth);
        narrow = math.max(narrow, p.minIntrinsicWidth);
        p.dispose();
      }

      take(headers[c], headerStyle);
      for (final cell in columns[c]) {
        take(cell, styles[c]);
      }
      natural.add(wide.ceilToDouble() + 1);
      tight.add(narrow.ceilToDouble() + 1);
    }
    return (natural: natural, tight: tight);
  }

  double sum(List<double> values) => values.fold(0, (a, b) => a + b);

  ItemsTablePlan plan(List<double> widths, double scale, bool wrap) =>
      ItemsTablePlan(
        nameWidth: math.max(0, available - sum(widths)),
        numberWidths: widths,
        numberScale: scale,
        numbersWrap: wrap,
        chrome: chrome,
      );

  final full = measure(1);
  if (available - sum(full.natural) >= minName) {
    return plan(full.natural, 1, false);
  }

  // The numbers at full size inside [budget], wrapped: start from the
  // wrapped widths and let the columns that gain the least from it have
  // their one-line width back first — as few cells wrap as the width
  // allows. Null when they do not fit even wrapped.
  ({List<double> widths, bool wraps})? wrapped(double budget) {
    if (sum(full.tight) > budget) return null;
    final widths = [...full.tight];
    var spare = budget - sum(widths);
    final order = [for (var c = 0; c < columns.length; c++) c]
      ..sort((a, b) => (full.natural[a] - full.tight[a])
          .compareTo(full.natural[b] - full.tight[b]));
    for (final c in order) {
      final extra = full.natural[c] - full.tight[c];
      if (extra <= spare) {
        widths[c] = full.natural[c];
        spare -= extra;
      }
    }
    final wraps = [
      for (var c = 0; c < widths.length; c++) widths[c] < full.natural[c],
    ].contains(true);
    return (widths: widths, wraps: wraps);
  }

  // Smaller numbers inside [budget], not below [floor]. Text does not
  // scale exactly linearly (rounding, hinting): measure again at each step.
  ({List<double> widths, double scale})? smaller(double budget, double floor) {
    var scale = math.min(1.0, budget / sum(full.tight));
    for (var i = 0; i < 60 && scale >= floor; i++) {
      final at = measure(scale);
      if (sum(at.tight) <= budget) return (widths: at.tight, scale: scale);
      scale *= 0.97;
    }
    return null;
  }

  for (final keep in [minName, hardMinName]) {
    final fit = wrapped(available - keep);
    if (fit != null) return plan(fit.widths, 1, fit.wraps);
  }
  // Smaller, but never below the smallest size a number is printed at.
  final smallest =
      itemsTableMinNumberFont(base, width: width, minFont: minNumberFont);
  final floor = smallest / base;
  final shrunk = smaller(available - hardMinName, floor);
  if (shrunk != null) return plan(shrunk.widths, shrunk.scale, true);
  // Where that size is the one 1.4.4 held to — 80 mm, and 58 mm up to
  // font 28 — the table stays 1.4.4's to the end: the item column squeezed
  // to its header, for as long as the numbers keep that size. (Where the
  // size was raised the name is not squeezed: the row changes.)
  if (smallest <= minNumberFont) {
    final squeezed = smaller(available - nameHeaderWidth, floor);
    if (squeezed != null) return plan(squeezed.widths, squeezed.scale, true);
  }

  // THE ROW CHANGES, NOT THE DIGITS (app 1.4.5): the name on a line of its
  // own, the numbers under it with the whole table to themselves — one
  // column's padding and lines instead of four, and no share kept for the
  // name beside them.
  final gap = itemsTableGap(base);
  final inner = math.max(0.0, width - chrome);
  final room = inner - gap * (columns.length - 1);
  ItemsTablePlan stacked(List<double> widths, double scale, bool wrap) =>
      ItemsTablePlan(
        nameWidth: inner,
        numberWidths: widths,
        numberScale: scale,
        numbersWrap: wrap,
        chrome: chrome,
        form: ItemsTableForm.stacked,
        gap: gap,
      );
  if (sum(full.natural) <= room) return stacked(full.natural, 1, false);
  final fit = wrapped(room);
  if (fit != null) return stacked(fit.widths, 1, fit.wraps);
  final small = smaller(room, floor);
  if (small != null) return stacked(small.widths, small.scale, true);

  // Not even a line to themselves holds them at that size: every number
  // on a line of its own beside its label, at full size.
  return ItemsTablePlan(
    nameWidth: inner,
    numberWidths: const [],
    numberScale: 1,
    numbersWrap: false,
    chrome: chrome,
    form: ItemsTableForm.pairs,
  );
}

/// The items as a table. Column order follows the ambient direction — the
/// INVOICE language's, set by the paper: Item at the right on an Arabic
/// paper, at the left on an English or Turkish one.
///
/// With unit prices switched off (and on a return, which has none) the
/// Price column is left out; the unit is part of the quantity ("2.5 kg"),
/// exactly as in the list layout.
class InvoiceItemsTable extends StatelessWidget {
  const InvoiceItemsTable({
    super.key,
    required this.rows,
    required this.headers,
    required this.showCode,
    required this.showPrice,
    required this.base,
    required this.body,
    required this.bold,
  });

  final List<ItemsTableRow> rows;
  final ItemsTableHeaders headers;
  final bool showCode;
  final bool showPrice;

  /// The paper's base font size, in dots.
  final double base;

  /// The paper's own styles (its font family and fallback for the INVOICE
  /// language): the cells are measured and drawn with exactly these.
  final TextStyle body;
  final TextStyle bold;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final line = itemsTableLine(base);
    final pad = itemsTablePad(base);
    final rowPad = itemsTableRowPad(base);

    final columns = <List<String>>[
      [for (final r in rows) r.text.quantity],
      if (showPrice) [for (final r in rows) r.text.unitPrice ?? ''],
      [for (final r in rows) r.text.total],
    ];
    final columnHeaders = [
      headers.qty,
      if (showPrice) headers.price,
      headers.total,
    ];
    final columnStyles = [body, if (showPrice) body, bold];
    final aligns = [
      TextAlign.center,
      if (showPrice) TextAlign.end,
      TextAlign.end,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final plan = planItemsTable(
          width: constraints.maxWidth,
          base: base,
          columns: columns,
          headers: columnHeaders,
          styles: columnStyles,
          headerStyle: bold,
          direction: direction,
          nameHeader: headers.item,
          nameWord: _widestNameWord(direction),
        );

        TextStyle scaled(TextStyle style) => plan.numberScale == 1
            ? style
            : style.copyWith(fontSize: style.fontSize! * plan.numberScale);

        final cellPadding = EdgeInsets.symmetric(
          horizontal: pad + line,
          vertical: rowPad + line,
        );

        Widget cell(Widget child) => Padding(padding: cellPadding, child: child);

        Widget number(String text, TextStyle style, TextAlign align) => Text(
              text,
              style: scaled(style),
              textAlign: align,
              softWrap: plan.numbersWrap,
            );

        Widget name(int i) => _NameCell(
              row: rows[i],
              showCode: showCode,
              gap: base * 0.4,
              style: body,
            );

        // The other two forms are one column wide: the frame and a line
        // between the items, no lines between the numbers.
        Widget oneColumn(List<TableRow> tableRows, {required bool header}) =>
            Table(
              key: const ValueKey('invoice-items-table'),
              textDirection: direction,
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              border: _GridBorder(line, headerRule: header),
              columnWidths: {
                0: FixedColumnWidth(plan.nameWidth + plan.chrome),
              },
              children: tableRows,
            );

        if (plan.form == ItemsTableForm.stacked) {
          // Qty at the start edge, under the name; the last number (the
          // total) at the end edge; the same widths on every row, so the
          // numbers stand in columns.
          final last = columns.length - 1;
          Widget numbers(List<String> texts, List<TextStyle> styles) => Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = 0; c <= last; c++)
                    SizedBox(
                      width: plan.numberWidths[c],
                      child: number(
                        texts[c],
                        styles[c],
                        c == 0 && last > 0 ? TextAlign.start : TextAlign.end,
                      ),
                    ),
                ],
              );
          return oneColumn(
            header: true,
            [
              TableRow(
                key: const ValueKey('items-table-header'),
                children: [
                  cell(Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(headers.item, style: bold),
                      numbers(
                        columnHeaders,
                        [for (final _ in columnHeaders) bold],
                      ),
                    ],
                  )),
                ],
              ),
              for (var i = 0; i < rows.length; i++)
                TableRow(
                  children: [
                    cell(Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        name(i),
                        numbers(
                          [for (final column in columns) column[i]],
                          columnStyles,
                        ),
                      ],
                    )),
                  ],
                ),
            ],
          );
        }

        if (plan.form == ItemsTableForm.pairs) {
          // No header row: every number carries its label.
          return oneColumn(
            header: false,
            [
              for (var i = 0; i < rows.length; i++)
                TableRow(
                  children: [
                    cell(Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        name(i),
                        for (var c = 0; c < columns.length; c++)
                          PaperPair(
                            label: columnHeaders[c],
                            gap: base * 0.4,
                            value: Text(columns[c][i], style: columnStyles[c]),
                          ),
                      ],
                    )),
                  ],
                ),
            ],
          );
        }

        final tableRows = <TableRow>[
          TableRow(
            key: const ValueKey('items-table-header'),
            children: [
              cell(Text(headers.item, style: bold)),
              for (var c = 0; c < columnHeaders.length; c++)
                cell(number(columnHeaders[c], bold, aligns[c])),
            ],
          ),
          for (var i = 0; i < rows.length; i++)
            TableRow(
              children: [
                cell(_NameCell(
                  row: rows[i],
                  showCode: showCode,
                  gap: base * 0.4,
                  style: body,
                )),
                for (var c = 0; c < columns.length; c++)
                  cell(number(columns[c][i], columnStyles[c], aligns[c])),
              ],
            ),
        ];

        return Table(
          key: const ValueKey('invoice-items-table'),
          textDirection: direction,
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          border: _GridBorder(line),
          columnWidths: {
            0: FixedColumnWidth(plan.nameWidth + plan.chrome),
            for (var c = 0; c < plan.numberWidths.length; c++)
              c + 1: FixedColumnWidth(plan.numberWidths[c] + plan.chrome),
          },
          children: tableRows,
        );
      },
    );
  }

  /// The widest word of any item name, with the code and the gap before it
  /// when codes are printed: what the item cell needs not to break a word.
  double _widestNameWord(TextDirection direction) {
    var widest = 0.0;
    for (final row in rows) {
      final code = row.code;
      var prefix = 0.0;
      if (showCode && code != null && code.isNotEmpty) {
        final p = _painter(code, body, TextDirection.ltr);
        prefix = p.maxIntrinsicWidth + base * 0.4;
        p.dispose();
      }
      final p = _painter(row.name, body, direction);
      widest = math.max(widest, prefix + p.minIntrinsicWidth);
      p.dispose();
    }
    return widest;
  }
}

class _NameCell extends StatelessWidget {
  const _NameCell({
    required this.row,
    required this.showCode,
    required this.gap,
    required this.style,
  });

  final ItemsTableRow row;
  final bool showCode;
  final double gap;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final code = row.code;
    if (!showCode || code == null || code.isEmpty) {
      return Text(row.name, style: style);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(code, style: style, textDirection: TextDirection.ltr),
        SizedBox(width: gap),
        Expanded(child: Text(row.name, style: style)),
      ],
    );
  }
}

/// The table's lines, drawn as whole-dot rectangles with antialiasing off —
/// like [PaperRule]'s dashes — so each one is solid black after the 1-bit
/// conversion, whatever fraction of a dot the rows end at. The line under
/// the header row is twice as thick.
class _GridBorder extends TableBorder {
  const _GridBorder(this.thickness, {this.headerRule = true});

  final double thickness;

  /// The first row is a header: the line under it is twice as thick.
  final bool headerRule;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    required Iterable<double> rows,
    required Iterable<double> columns,
  }) {
    final paint = Paint()
      ..color = _ink
      ..isAntiAlias = false;
    final t = thickness;
    final left = rect.left.roundToDouble();
    final top = rect.top.roundToDouble();
    final right = rect.right.roundToDouble();
    final bottom = rect.bottom.roundToDouble();

    void horizontal(double y, double height) => canvas.drawRect(
          Rect.fromLTWH(left, (y - height / 2).roundToDouble(), right - left,
              height),
          paint,
        );

    for (final x in columns) {
      canvas.drawRect(
        Rect.fromLTWH(
          (rect.left + x - t / 2).roundToDouble(),
          top,
          t,
          bottom - top,
        ),
        paint,
      );
    }
    var first = headerRule;
    for (final y in rows) {
      horizontal(rect.top + y, first ? 2 * t : t);
      first = false;
    }
    // The frame.
    canvas
      ..drawRect(Rect.fromLTWH(left, top, right - left, t), paint)
      ..drawRect(Rect.fromLTWH(left, bottom - t, right - left, t), paint)
      ..drawRect(Rect.fromLTWH(left, top, t, bottom - top), paint)
      ..drawRect(Rect.fromLTWH(right - t, top, t, bottom - top), paint);
  }

  @override
  bool operator ==(Object other) =>
      other is _GridBorder &&
      other.thickness == thickness &&
      other.headerRule == headerRule;

  @override
  int get hashCode => Object.hash(_GridBorder, thickness, headerRule);
}
