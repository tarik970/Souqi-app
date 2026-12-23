import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/constants/settings_keys.dart';
import '../../core/format/region_format.dart';
import '../../core/l10n/languages.dart';
import '../../core/money/money_format.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/printing/pdf_fonts.dart';
import '../../core/providers.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/report/debt_report_pdf.dart' show ReportFonts;
import '../debts/report/report_providers.dart' show reportFontsProvider;
import '../invoice/invoice_output.dart';
import '../invoice/invoice_providers.dart' show nativeBridgeProvider;
import '../invoice/output_messages.dart';
import '../reports/list_filter_bar.dart';
import '../security/audit_providers.dart';
import 'activity_filter_screen.dart';
import 'activity_text.dart';

/// THE LOG AS A FILE (app 2.0.4): the lines of the filter on screen, in Excel
/// or as a PDF, handed to the phone's share sheet. Never more than the reader
/// sees on the screen.

/// The most lines of one file: more is no longer a file a phone opens.
const int activityExcelLines = 50000;
const int activityPdfLines = 2000;

/// One line, ready to be written.
class ActivityFileLine {
  const ActivityFileLine({
    required this.at,
    required this.user,
    required this.device,
    required this.what,
    required this.details,
    this.amountMinor,
  });

  final DateTime at;
  final String user;
  final String device;
  final String what;
  final String details;
  final int? amountMinor;
}

/// Everything the file says.
class ActivityFile {
  const ActivityFile({
    required this.shopName,
    required this.language,
    required this.lines,
    required this.filter,
    required this.madeAt,
    required this.withUsers,
    required this.withDevices,
    this.cut = false,
    this.dateFormat = 'yyyy-mm-dd',
    this.decimals = 0,
    this.symbol = '',
  });

  final String shopName;
  final String language;

  /// Newest first.
  final List<ActivityFileLine> lines;

  /// The filter in words; empty = everything.
  final String filter;
  final DateTime madeAt;
  final bool withUsers;
  final bool withDevices;

  /// There were more lines than the file holds.
  final bool cut;

  /// How a spreadsheet writes a date in this shop.
  final String dateFormat;
  final int decimals;
  final String symbol;

  bool get rightToLeft => isRtlLanguage(language);
}

String _count(int n, String language) =>
    formatMinor(n, decimals: 0, locale: language);

/// The spreadsheet: one line of the log in a row, the amounts as numbers.
Uint8List buildActivityXlsx(ActivityFile file, AppLocalizations l10n) {
  final sheet = XlsxSheet(
    name: 'Souqi',
    rightToLeft: file.rightToLeft,
  );
  XlsxText head(String text) => XlsxText(text, style: XlsxStyle.header);
  sheet.add([
    head(l10n.actDetailWhen),
    if (file.withUsers) head(l10n.actFilterUser),
    if (file.withDevices) head(l10n.actFilterDevice),
    head(l10n.actColWhat),
    head(l10n.actDetailWhat),
    head(l10n.actColAmount),
  ]);
  for (final line in file.lines) {
    sheet.add([
      XlsxDate(line.at.toLocal(), withTime: true),
      if (file.withUsers) XlsxText(line.user),
      if (file.withDevices) XlsxText(line.device),
      XlsxText(line.what),
      XlsxText(line.details),
      if (line.amountMinor case final minor?)
        XlsxMoney(minor, decimals: file.decimals)
      else
        null,
    ]);
  }
  if (file.cut) {
    sheet.add([
      null,
      XlsxText(l10n.actExportCut(_count(file.lines.length, file.language))),
    ]);
  }
  return XlsxWorkbook(
    sheets: [sheet],
    moneyDecimals: file.decimals,
    moneySymbol: file.symbol,
    dateFormat: file.dateFormat,
  ).encode();
}

/// The PDF: A4, the shop and the filter on top of every page.
Future<pw.Document> buildActivityPdf(
  ActivityFile file,
  AppLocalizations l10n,
  ReportFonts fonts,
) async {
  await initializeDateFormatting(file.language);
  final rtl = file.rightToLeft;
  List<T> ordered<T>(List<T> cells) => rtl ? cells.reversed.toList() : cells;
  String typed(String text) => rtl ? bidiPassSafe(text) : text;
  final when = shortDateFormat(file.language).add_Hm();
  const rule = PdfColor.fromInt(0xFFB9C7C0);

  pw.Widget cell(String text, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        child: pw.Text(
          typed(text),
          maxLines: 8,
          style: pw.TextStyle(
            fontSize: 8,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            fontFallback: fonts.fallbackFor(file.language, bold: bold),
          ),
        ),
      );

  final widths = [
    1.9,
    if (file.withUsers) 1.4,
    if (file.withDevices) 1.4,
    2.2,
    5.0,
  ];
  final document = pw.Document(title: l10n.auditLogTitle, creator: 'Souqi');
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 24, 28, 24),
      textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      theme: fonts.themeFor(file.language),
      maxPages: 100000,
      header: (context) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 8),
        padding: const pw.EdgeInsets.only(bottom: 5),
        decoration: const pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(width: 1)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              typed(
                [
                  if (file.shopName.isNotEmpty) file.shopName,
                  l10n.auditLogTitle,
                ].join(' · '),
              ),
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                fontFallback: fonts.fallbackFor(file.language, bold: true),
              ),
            ),
            pw.Text(
              typed(
                [
                  when.format(file.madeAt.toLocal()),
                  if (file.filter.isNotEmpty) l10n.actExportFilter(file.filter),
                ].join(' · '),
              ),
              style: const pw.TextStyle(fontSize: 9),
            ),
          ],
        ),
      ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.center,
        margin: const pw.EdgeInsets.only(top: 6),
        child: pw.Text(
          l10n.reportPageOf(
            _count(context.pageNumber, file.language),
            _count(context.pagesCount, file.language),
          ),
          style: const pw.TextStyle(fontSize: 8),
        ),
      ),
      build: (context) => [
        if (file.cut)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Text(
              typed(
                l10n.actExportCut(_count(file.lines.length, file.language)),
              ),
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
        pw.Table(
          border: const pw.TableBorder(
            horizontalInside: pw.BorderSide(color: rule, width: 0.5),
            bottom: pw.BorderSide(color: rule, width: 0.5),
          ),
          columnWidths: {
            for (final (i, width) in ordered(widths).indexed)
              i: pw.FlexColumnWidth(width),
          },
          children: [
            pw.TableRow(
              repeat: true,
              children: ordered([
                cell(l10n.actDetailWhen, bold: true),
                if (file.withUsers) cell(l10n.actFilterUser, bold: true),
                if (file.withDevices) cell(l10n.actFilterDevice, bold: true),
                cell(l10n.actColWhat, bold: true),
                cell(l10n.actDetailWhat, bold: true),
              ]),
            ),
            for (final line in file.lines)
              pw.TableRow(
                children: ordered([
                  cell(when.format(line.at.toLocal())),
                  if (file.withUsers) cell(line.user),
                  if (file.withDevices) cell(line.device),
                  cell(line.what),
                  cell(line.details),
                ]),
              ),
          ],
        ),
      ],
    ),
  );
  return document;
}

/// Reads the lines of [query] and puts them into words.
Future<ActivityFile> readActivityFile(
  Ref ref,
  ActivityQuery query, {
  required int most,
}) async {
  // (Read, not watched: a file is what the log was at this moment.)
  await ref.read(currenciesProvider.future);
  final base = await ref.read(baseCurrencyProvider.future);
  final text = ref.read(activityTextProvider);
  final l10n = text.l10n;
  final where = ref.read(whoWhereProvider);
  final filter = query.filter;
  final repository = ref.read(activityRepositoryProvider);
  final read = await repository.all(
    filter,
    max: most,
    reach: await repository.reach(
      query.reader.scope,
      reader: query.reader.userId,
    ),
    labels: {
      for (final action in AuditAction.values)
        action.db: auditActionLabel(l10n, action.db),
    },
  );
  final dates = shortDateFormat(text.locale);
  String? userName;
  if (filter.userId case final id?) {
    userName = (await ref.read(userRepositoryProvider).users(includeRemoved: true))
        .where((user) => user.id == id)
        .firstOrNull
        ?.name;
  }
  final words = [
    if (filter.from case final from?)
      if (filter.to case final to?)
        l10n.periodRangeLabel(
          dates.format(from),
          dates.format(to.subtract(const Duration(days: 1))),
        ),
    ?userName,
    for (final word in activityFilterWords(
      l10n,
      filter,
      money: text.amount,
      device: (no) => where.deviceInFull(l10n, no) ?? l10n.syncDeviceNo(no),
      action: (db) => auditActionLabel(l10n, db),
      product: switch (filter.productId) {
        final id? =>
          (await ref.read(productRepositoryProvider).getById(id))?.name,
        null => null,
      },
      customer: switch (filter.customerId) {
        final id? =>
          (await ref.read(customerRepositoryProvider).getById(id))?.name,
        null => null,
      },
    ))
      word.text,
    if (filter.text.isNotEmpty) '"${filter.text}"',
  ];
  final lines = <ActivityFileLine>[];
  for (final (index, entry) in read.entries.indexed) {
    // A long log is put into words in pieces: the till goes on.
    if (index % 500 == 499) await Future<void>.delayed(Duration.zero);
    lines.add(
      ActivityFileLine(
        at: entry.createdAt,
        user: entry.userName ?? '',
        device: where.deviceInFull(l10n, entry.deviceNo) ?? '',
        what: text.title(entry),
        details: text.facts(entry).join(' · '),
        // (A cost is not said to who may not see costs.)
        amountMinor: text.amountOf(entry),
      ),
    );
  }
  return ActivityFile(
    shopName: await ref
        .read(settingsRepositoryProvider)
        .getString(SettingsKeys.shopName),
    language: text.locale,
    lines: lines,
    filter: words.join(' · '),
    madeAt: ShopClock.now(),
    withUsers: lines.any((line) => line.user.isNotEmpty),
    withDevices: where.devices != null,
    cut: read.more,
    dateFormat: spreadsheetDateFormat(text.locale),
    decimals: base.decimalPlaces,
    symbol: base.symbol.isEmpty ? base.code : base.symbol,
  );
}

/// The exports.
class ActivityExporter {
  ActivityExporter(this._ref);

  final Ref _ref;

  Future<ActivityFile> share(ActivityQuery query, {required bool pdf}) async {
    await ensureLicensedOutput(_ref);
    final file = await readActivityFile(
      _ref,
      query,
      most: pdf ? activityPdfLines : activityExcelLines,
    );
    final Uint8List bytes;
    if (pdf) {
      final fonts = await _ref.read(reportFontsProvider)();
      final document = await buildActivityPdf(
        file,
        lookupAppLocalizations(Locale(file.language)),
        fonts,
      );
      bytes = await document.save();
    } else {
      // Fifty thousand rows are packed beside the screen, not under it.
      bytes = await _packed(file);
    }
    final directory = await _ref.read(outputDirectoryProvider)();
    String two(int n) => '$n'.padLeft(2, '0');
    final now = file.madeAt.toLocal();
    final path = p.join(
      directory.path,
      'activity-${now.year}-${two(now.month)}-${two(now.day)}'
      '.${pdf ? 'pdf' : 'xlsx'}',
    );
    await File(path).writeAsBytes(bytes, flush: true);
    await _ref.read(nativeBridgeProvider).shareFile(
          filePath: path,
          mimeType: pdf ? 'application/pdf' : XlsxWorkbook.mimeType,
          text: '${file.shopName} ${_ref.read(activityTextProvider).l10n.auditLogTitle}'
              .trim(),
        );
    return file;
  }
}

Future<Uint8List> _packed(ActivityFile file) => Isolate.run(
      () => buildActivityXlsx(
        file,
        lookupAppLocalizations(Locale(file.language)),
      ),
    );

final activityExporterProvider =
    Provider<ActivityExporter>((ref) => ActivityExporter(ref));

/// "Export" on top of the log: Excel or PDF.
class ActivityExportButton extends ConsumerStatefulWidget {
  const ActivityExportButton({super.key, required this.query});

  final ActivityQuery query;

  @override
  ConsumerState<ActivityExportButton> createState() =>
      _ActivityExportButtonState();
}

class _ActivityExportButtonState extends ConsumerState<ActivityExportButton> {
  bool _busy = false;

  Future<void> _export({required bool pdf}) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() => _busy = true);
    say(l10n.actExportWorking);
    try {
      final file = await ref
          .read(activityExporterProvider)
          .share(widget.query, pdf: pdf);
      messenger.hideCurrentSnackBar();
      if (file.cut) {
        say(l10n.actExportCut(_count(file.lines.length, file.language)));
      }
    } on OutputException catch (problem) {
      say(outputFailureMessage(l10n, problem));
    } on Object {
      say(l10n.actExportFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<bool>(
      key: const ValueKey('activity-export'),
      enabled: !_busy,
      tooltip: l10n.actExport,
      icon: const Icon(Icons.ios_share),
      onSelected: (pdf) => _export(pdf: pdf),
      itemBuilder: (_) => [
        PopupMenuItem(
          key: const ValueKey('activity-export-xlsx'),
          value: false,
          child: Text(l10n.actExportExcel),
        ),
        PopupMenuItem(
          key: const ValueKey('activity-export-pdf'),
          value: true,
          child: Text(l10n.actExportPdf),
        ),
      ],
    );
  }
}
