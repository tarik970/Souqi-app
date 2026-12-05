import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:souqi/core/printing/pdf_fonts.dart';
import 'package:souqi/features/debts/report/debt_report_pdf.dart';

/// WHAT AN A4 DOCUMENT REALLY DRAWS, for the A4 tests.
///
/// An A4 document is real text: the pdf package shapes each word and hands
/// it to the font. [RecordingFont] is the app's own font (Tajawal with the
/// bidi-safe behaviour of lib/core/printing/pdf_fonts.dart) that also notes
/// every word it is asked to write and on which page — so a test reads the
/// document back word by word instead of trusting that "it built".
///
/// Arabic arrives SHAPED (presentation forms, in visual order), so a test
/// never compares it with the typed word: [A4Probe.shaped] gives the drawn
/// form of a phrase, set the way a correct right-to-left text is set.

ByteData _asset(String path) =>
    ByteData.sublistView(File(path).readAsBytesSync());

typedef _Sink = void Function(PdfStream stream, String word);

/// Tajawal that tells [sink] every word written with it.
class RecordingFont extends pw.TtfFont {
  RecordingFont(super.data, this._sink);

  final _Sink _sink;

  @override
  PdfFont buildFont(PdfDocument pdfDocument) =>
      _RecordingPdfFont(pdfDocument, data, _sink);
}

class _RecordingPdfFont extends PdfTtfFont {
  _RecordingPdfFont(super.pdfDocument, super.bytes, this._sink);

  final _Sink _sink;

  // Exactly what BidiSafeTtfFont does (its PdfFont is private to the app).
  @override
  bool isRuneSupported(int charCode) =>
      isBidiControl(charCode) || super.isRuneSupported(charCode);

  @override
  PdfFontMetrics glyphMetrics(int charCode) => isBidiControl(charCode)
      ? PdfFontMetrics.zero
      : super.glyphMetrics(charCode);

  @override
  void putText(PdfStream stream, String text) {
    final written = stripBidiControls(text);
    _sink(stream, written);
    super.putText(stream, written);
  }
}

ReportFonts _recordingFonts(_Sink sink) => ReportFonts(
      regular: RecordingFont(_asset(ReportFonts.regularAsset), sink),
      bold: RecordingFont(_asset(ReportFonts.boldAsset), sink),
      // Barlow, the Latin companion (app 1.1.1): what a Turkish document is
      // set in, and what stands behind Tajawal for a Turkish letter.
      latinRegular:
          RecordingFont(_asset(ReportFonts.latinRegularAsset), sink),
      latinBold: RecordingFont(_asset(ReportFonts.latinBoldAsset), sink),
    );

/// The fonts the app itself uses (the bidi-safe wrapper), from the assets.
ReportFonts a4RealFonts() => ReportFonts.fromBytes(
      regular: _asset(ReportFonts.regularAsset),
      bold: _asset(ReportFonts.boldAsset),
      latinRegular: _asset(ReportFonts.latinRegularAsset),
      latinBold: _asset(ReportFonts.latinBoldAsset),
    );

/// Runs [body], catching the pdf package's "Unable to find a font to draw…"
/// lines instead of printing them.
Future<T> _catchingWarnings<T>(
  List<String> warnings,
  FutureOr<T> Function() body,
) async =>
    runZoned(
      () async => body(),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => line.contains('Unable to find')
            ? warnings.add(line)
            : parent.print(zone, line),
      ),
    );

/// One A4 document, built and written out: what is on each page.
class A4Capture {
  A4Capture._({
    required this.pages,
    required this.warnings,
    required this.bytes,
    required this.formats,
  });

  /// The words of every page, in the order they were drawn.
  final List<List<String>> pages;

  /// "Unable to find a font…" lines, from the build with the recording font
  /// AND from the build with the app's real fonts.
  final List<String> warnings;

  /// The PDF made with the app's real fonts.
  final Uint8List bytes;

  /// The size of every page.
  final List<PdfPageFormat> formats;

  int get pageCount => formats.length;

  List<String> get words => [for (final page in pages) ...page];

  /// Every word of the document, a space between two.
  String get text => words.join(' ');

  String pageText(int index) => pages[index].join(' ');

  int count(String word) => words.where((w) => w == word).length;

  /// Builds the document twice — with the recording font (the words) and
  /// with the app's own fonts (the file a customer gets) — and writes both
  /// out, which is when the pages are painted.
  static Future<A4Capture> of(
    pw.Document Function(ReportFonts fonts) build,
  ) async {
    final warnings = <String>[];
    final byStream = <PdfStream, List<String>>{};
    final recording = _recordingFonts(
      (stream, word) => (byStream[stream] ??= []).add(word),
    );
    await _catchingWarnings(warnings, () => build(recording).save());

    late pw.Document real;
    final bytes = await _catchingWarnings(warnings, () {
      real = build(a4RealFonts());
      return real.save();
    });
    return A4Capture._(
      // One content stream per page, first written in page order.
      pages: byStream.values.toList(),
      warnings: warnings,
      bytes: bytes,
      formats: [
        for (final page in real.document.pdfPageList.pages) page.pageFormat,
      ],
    );
  }
}

/// A drawn piece of text and where it starts on the page (PDF points, x
/// from the left edge, y from the bottom).
typedef A4Run = ({String text, double x, double y});

class _Recorder extends PdfGraphics {
  _Recorder(PdfPage page) : super(page, PdfStream());

  final runs = <A4Run>[];

  @override
  void drawString(
    PdfFont font,
    double size,
    String s,
    double x,
    double y, {
    double? charSpace,
    double? wordSpace,
    double? scale,
    PdfTextRenderingMode mode = PdfTextRenderingMode.fill,
    double? rise,
  }) {
    // Widgets paint their children under a translation: the place on the
    // page is the point taken through the current matrix.
    final m = getTransform().storage;
    runs.add((
      text: stripBidiControls(s),
      x: m[0] * x + m[4] * y + m[12],
      y: m[1] * x + m[5] * y + m[13],
    ));
  }
}

/// Lays single widgets out, to see WHERE their words go.
class A4Probe {
  A4Probe(this.fonts);

  final ReportFonts fonts;

  /// The words [widget] draws when laid out [width] points wide on a page
  /// of the given direction, with any font warnings.
  ({List<A4Run> runs, List<String> warnings}) paint(
    pw.Widget widget, {
    required bool rtl,
    double width = 527,
  }) {
    final document = PdfDocument();
    final page = PdfPage(document, pageFormat: PdfPageFormat.a4);
    final recorder = _Recorder(page);
    final context =
        pw.Context(document: document, page: page, canvas: recorder);
    final root = pw.Theme(
      data: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
      child: pw.Directionality(
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        child: widget,
      ),
    );
    final warnings = <String>[];
    runZoned(
      () {
        root.layout(context, pw.BoxConstraints(maxWidth: width));
        root.paint(context);
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => line.contains('Unable to find')
            ? warnings.add(line)
            : parent.print(zone, line),
      ),
    );
    return (runs: recorder.runs, warnings: warnings);
  }

  /// The words of one line as they sit on the page, LEFT TO RIGHT.
  List<String> leftToRight(
    pw.Widget widget, {
    required bool rtl,
    double width = 527,
  }) {
    final runs = paint(widget, rtl: rtl, width: width).runs.toList()
      ..sort((a, b) => a.x.compareTo(b.x));
    return [for (final run in runs) run.text];
  }

  /// [phrase] as a correct right-to-left text draws it: its words shaped,
  /// in the order they are written out.
  List<String> shaped(String phrase) => [
        for (final run in paint(
          pw.Text(phrase, textDirection: pw.TextDirection.rtl),
          rtl: true,
        ).runs)
          run.text,
      ];

  /// One Arabic word, shaped.
  String word(String arabic) => shaped(arabic).single;
}

/// An Arabic LETTER as typed (not yet shaped into a presentation form).
/// Marks such as the tanween have no shaped form and are left out.
bool isUnshapedArabicLetter(int rune) =>
    (rune >= 0x0621 && rune <= 0x063A) || (rune >= 0x0641 && rune <= 0x064A);
