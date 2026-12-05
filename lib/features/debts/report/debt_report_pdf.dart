import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/money/money_format.dart';
import '../../../core/printing/pdf_fonts.dart';
import '../../../domain/models/debt.dart';
import '../../../domain/models/debt_report.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../debt_text.dart';
import '../../../core/format/region_format.dart';
import '../../../core/text/app_fonts.dart';

/// The fonts the PDFs are set in — bundled, never downloaded: the app's own
/// Tajawal ([regular], [bold]), which shapes Arabic and carries Latin
/// letters and digits, and its Latin companion Barlow ([latinRegular],
/// [latinBold]), which has the Turkish letters Tajawal lacks. Built
/// bidi-safe, so the marks in Arabic dates and amounts order the text
/// instead of printing as boxes (see pdf_fonts.dart).
///
/// WHICH ONE LEADS follows lib/core/text/app_fonts.dart: a Turkish document
/// is set in Barlow with Tajawal behind it, every other one in Tajawal with
/// Barlow behind it — ask [baseFor], [boldFor], [fallbackFor], [themeFor].
/// Without the Latin pair (a test that loads Tajawal only) everything is
/// Tajawal, as before 1.1.1.
class ReportFonts {
  const ReportFonts({
    required this.regular,
    required this.bold,
    this.latinRegular,
    this.latinBold,
  });

  ReportFonts.fromBytes({
    required ByteData regular,
    required ByteData bold,
    ByteData? latinRegular,
    ByteData? latinBold,
  })  : regular = bidiSafeTtf(regular),
        bold = bidiSafeTtf(bold),
        latinRegular = latinRegular == null ? null : bidiSafeTtf(latinRegular),
        latinBold = latinBold == null ? null : bidiSafeTtf(latinBold);

  /// Tajawal.
  final pw.Font regular;
  final pw.Font bold;

  /// Barlow; null = not loaded.
  final pw.Font? latinRegular;
  final pw.Font? latinBold;

  static const String regularAsset = FontAssets.arabicRegular;
  static const String boldAsset = FontAssets.arabicBold;
  static const String latinRegularAsset = FontAssets.latinRegular;
  static const String latinBoldAsset = FontAssets.latinBold;

  bool _latinLeads(String language) =>
      language.startsWith('tr') && latinRegular != null;

  /// The font of ordinary text in a document in [language].
  pw.Font baseFor(String language) =>
      _latinLeads(language) ? latinRegular! : regular;

  /// The font of bold text.
  pw.Font boldFor(String language) =>
      _latinLeads(language) ? (latinBold ?? latinRegular!) : bold;

  /// What stands behind them, for a letter they have no glyph for: the
  /// other family, in the same weight first.
  List<pw.Font> fallbackFor(String language, {bool bold = false}) {
    if (_latinLeads(language)) {
      return bold ? [this.bold, regular] : [regular, this.bold];
    }
    final latin = latinRegular;
    if (latin == null) return const [];
    final heavy = latinBold ?? latin;
    return bold ? [heavy, latin] : [latin, heavy];
  }

  /// The page theme of a document in [language].
  pw.ThemeData themeFor(String language) => pw.ThemeData.withFont(
        base: baseFor(language),
        bold: boldFor(language),
        fontFallback: fallbackFor(language),
      );

  /// Every font of a document in [language], the leading one first — for
  /// what asks "can this be drawn at all?".
  List<pw.Font> allFor(String language) => [
        baseFor(language),
        boldFor(language),
        ...fallbackFor(language),
      ];
}

/// A Table cannot run right to left by itself: an Arabic table gets its
/// columns in reverse, so the first column is on the right.
List<T> _ordered<T>(List<T> cells, bool rtl) =>
    rtl ? cells.reversed.toList() : cells;

/// The daily debt report as a PDF: A4 portrait, the shop and the date on
/// top of every page, "Page n of m" at the bottom, the summary and then
/// every debtor — as many pages as that takes.
///
/// Laid out with the pdf package's own text engine (vector text, real
/// Arabic shaping), not a captured picture: it runs in the background job,
/// where there is no screen to draw on, and a 500-debtor report stays a
/// small file.
Future<Uint8List> buildDebtReportPdf(
  DebtReportData data, {
  required ReportFonts fonts,
}) async {
  final doc = await buildDebtReportDocument(data, fonts: fonts);
  return doc.save();
}

/// The document itself, for a test that counts its pages.
Future<pw.Document> buildDebtReportDocument(
  DebtReportData data, {
  required ReportFonts fonts,
}) async {
  // The dates are written with intl's date formats, whose data for a
  // language must be loaded first. In the app the Material localizations
  // do that; the background engine has none, so it is done here — from the
  // data bundled with intl, offline.
  await initializeDateFormatting(data.language);
  return _document(data, fonts);
}

pw.Document _document(DebtReportData data, ReportFonts fonts) {
  final l10n = lookupAppLocalizations(Locale(data.language));
  final locale = data.language;
  final rtl = data.rightToLeft;
  final currency = data.currency;
  String money(int minor) => formatMinor(
        minor,
        decimals: currency.decimals,
        locale: locale,
        symbol: currency.label,
      );
  String count(int value) => formatMinor(value, decimals: 0, locale: locale);
  final dateFormat = shortDateFormat(locale);
  String date(DateTime? at) => at == null ? '' : dateFormat.format(at.toLocal());
  final generated =
      shortDateFormat(locale).add_Hm().format(data.generatedAt);

  const ink = PdfColor.fromInt(0xFF12332B);
  const rule = PdfColor.fromInt(0xFFB9C7C0);
  const shade = PdfColor.fromInt(0xFFE8EFEA);
  final small = pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
  // What the shop typed — its name, its customers' names — may be vocalised
  // ("أَحمد"), which the pdf package's right-to-left pass cannot take: see
  // [bidiPassSafe]. Left-to-right text skips that pass and is left as it is.
  String typed(String text) => rtl ? bidiPassSafe(text) : text;

  pw.Widget cell(
    String text, {
    bool bold = false,
    bool number = false,
    PdfColor? color,
  }) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: pw.Text(
          text,
          maxLines: 2,
          // Amounts line up at the end of the column in both directions.
          textAlign: number
              ? (rtl ? pw.TextAlign.left : pw.TextAlign.right)
              : null,
          style: pw.TextStyle(
            fontSize: 9,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            // A bold Turkish letter in an Arabic report comes from the bold
            // companion font, not the regular one.
            fontFallback: fonts.fallbackFor(data.language, bold: bold),
            color: color,
          ),
        ),
      );

  final s = data.summary;
  final summaryRows = <(String, String, bool)>[
    (l10n.reportTotalOutstanding, money(s.totalOutstandingBaseMinor), true),
    (l10n.reportDebtorsCount, count(s.debtorsCount), true),
    (l10n.reportOverdueCount, count(s.overdueCount), false),
    (l10n.reportCreditBalances, money(s.totalCreditBaseMinor), false),
    for (final bucket in AgingBucket.values)
      (
        '${l10n.reportAgingHeading}: ${agingBucketLabel(l10n, bucket)}',
        money(s.aging[bucket]),
        false,
      ),
    (l10n.reportCollectedToday, money(s.collectedTodayBaseMinor), false),
    (l10n.reportNewDebtToday, money(s.newDebtTodayBaseMinor), false),
  ];

  final summary = pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: rule, width: 0.5),
    ),
    columnWidths: {
      for (final (i, width) in _ordered([3.0, 2.0], rtl).indexed)
        i: pw.FlexColumnWidth(width),
    },
    children: [
      for (final (label, value, bold) in summaryRows)
        pw.TableRow(
          children: _ordered([
            cell(label, bold: bold),
            cell(value, bold: bold, number: true),
          ], rtl),
        ),
    ],
  );

  final headers = [
    l10n.reportColCustomer,
    l10n.reportColPhone,
    l10n.reportColBalance,
    l10n.reportColOldestUnpaid,
    l10n.lastPaymentLabel,
    l10n.reportColOverdue,
  ];
  const widths = [3.2, 2.2, 2.4, 1.7, 1.7, 1.0];
  final debtors = pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: rule, width: 0.5),
      bottom: pw.BorderSide(color: rule, width: 0.5),
    ),
    columnWidths: {
      for (final (i, width) in _ordered(widths, rtl).indexed)
        i: pw.FlexColumnWidth(width),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: shade),
        children: _ordered([
          for (final (i, header) in headers.indexed)
            cell(header, bold: true, number: i == 2),
        ], rtl),
      ),
      for (final d in data.debtors)
        pw.TableRow(
          children: _ordered([
            cell(typed(d.name)),
            // A phone number reads left to right in both languages.
            cell(d.phone ?? ''),
            cell(money(d.balanceBaseMinor), number: true),
            cell(date(d.oldestUnpaidAt)),
            cell(date(d.lastPaymentAt)),
            cell(
              d.overdue ? l10n.reportYes : l10n.reportNo,
              bold: d.overdue,
              color: d.overdue ? PdfColors.red800 : null,
            ),
          ], rtl),
        ),
    ],
  );

  final doc = pw.Document(
    title: '${l10n.reportTitle} ${DateFormat('yyyy-MM-dd').format(data.generatedAt)}',
    creator: 'Souqi',
    author: data.shopName.isEmpty ? null : data.shopName,
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 28),
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      theme: fonts.themeFor(data.language),
      // The check is a debug-build guard against runaway layouts; a shop
      // with thousands of debtors legitimately needs hundreds of pages.
      maxPages: 100000,
      header: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 10),
        padding: const pw.EdgeInsets.only(bottom: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: ink, width: 1)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (data.shopName.isNotEmpty)
              pw.Text(
                typed(data.shopName),
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: pw.FontWeight.bold,
                  fontFallback: fonts.fallbackFor(data.language, bold: true),
                  color: ink,
                ),
              ),
            pw.Text(
              '${l10n.reportTitle} · $generated · ${currency.code}',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ],
        ),
      ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.center,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text(
          l10n.reportPageOf(
            count(context.pageNumber),
            count(context.pagesCount),
          ),
          style: small,
        ),
      ),
      build: (context) => [
        pw.Text(
          l10n.reportSheetSummary,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            fontFallback: fonts.fallbackFor(data.language, bold: true),
            color: ink,
          ),
        ),
        pw.SizedBox(height: 4),
        summary,
        pw.SizedBox(height: 14),
        pw.Text(
          l10n.reportSheetDebtors,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            fontFallback: fonts.fallbackFor(data.language, bold: true),
            color: ink,
          ),
        ),
        pw.SizedBox(height: 4),
        if (data.debtors.isEmpty)
          pw.Text(l10n.reportNoDebtors, style: const pw.TextStyle(fontSize: 10))
        else
          debtors,
      ],
    ),
  );
  return doc;
}
