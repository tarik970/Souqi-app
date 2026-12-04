/// A4 OUTPUT (wholesale, app version 1.1.0): what happens to a document
/// whose format is A4 — Print through Android's system print dialog (any
/// WiFi or USB printer), Share PDF, Send on WhatsApp, Save to phone.
///
/// The thermal pipeline (`InvoiceOutput`, `LedgerPaperOutput`) is not
/// touched: a document goes this way only when [usesA4] says so, which is
/// never while the A4 feature is off.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;

import '../../config/features.dart';
import '../../config/wholesale.dart';
import '../../core/platform/native_bridge.dart';
import '../../domain/models/invoice_settings.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/report/debt_report_pdf.dart' show ReportFonts;
import '../debts/report/report_providers.dart' show reportFontsProvider;
import '../invoice/invoice_output.dart';
import '../invoice/invoice_providers.dart';
import 'a4_layout.dart';

/// Whether a document of [kind] goes out as A4 with [settings]: its stored
/// format says A4 AND the A4 feature is on (compiled, licensed, switched on
/// by the shop). The one question every output button asks.
bool usesA4(InvoiceSettings? settings, DocumentKind? kind) =>
    kind != null &&
    settings != null &&
    featureOn(Feature.a4) &&
    settings.formatOf(kind) == DocumentFormat.a4;

/// A document described just enough to go out as an A4 PDF.
class A4Paper {
  const A4Paper({
    required this.kind,
    required this.fileName,
    required this.caption,
    required this.build,
    this.customerPhone,
  });

  /// Which "document format" setting governs it.
  final DocumentKind kind;

  /// Without extension: "invoice-152", "statement-12-20261125".
  final String fileName;

  /// The short line that travels with the shared file and names the print
  /// job, in the invoice language.
  final String Function(AppLocalizations l10n) caption;

  /// The document itself (see a4_documents.dart).
  final Future<pw.Document> Function(A4Context context, {required bool copy})
      build;

  /// The customer's phone, as typed: adds "Send on WhatsApp".
  final String? customerPhone;
}

/// Turns an [A4Paper] into a PDF file and hands it to Android.
///
/// Every output is licensed like every other paper ([ensureLicensedOutput]),
/// and throws [OutputException] for failures the user can act on.
class A4Output {
  A4Output(this._ref);

  final Ref _ref;

  static const _pdfMime = 'application/pdf';

  /// Parsed once: the two fonts are a few hundred KB.
  ReportFonts? _fonts;

  NativeBridge get _bridge => _ref.read(nativeBridgeProvider);

  /// The settings exactly as the thermal papers get them — the license's
  /// shop name, the trial line, no debt lines while the ledger is off —
  /// with the currencies and the fonts.
  Future<A4Context> context() async {
    final render = await _ref.read(invoiceRenderContextProvider.future);
    final fonts = _fonts ??= await _ref.read(reportFontsProvider)();
    return A4Context(
      settings: render.settings,
      currencies: render.currencies,
      fonts: fonts,
    );
  }

  String _caption(A4Paper paper, InvoiceSettings settings) {
    final l10n = lookupAppLocalizations(Locale(settings.language));
    final text = paper.caption(l10n);
    final shop = settings.shopName.trim();
    return shop.isEmpty ? text : '$shop — $text';
  }

  /// "-a4": never the name of the receipt-strip PDF of the same document,
  /// which may sit in the same folder. A reprint gets its own name, so a
  /// copy never overwrites the original still waiting in the print dialog.
  String fileNameOf(A4Paper paper, {bool copy = false}) =>
      copy ? '${paper.fileName}-a4-copy.pdf' : '${paper.fileName}-a4.pdf';

  /// The document, laid out.
  Future<pw.Document> document(
    A4Paper paper, {
    bool copy = false,
    A4Context? context,
  }) async =>
      paper.build(context ?? await this.context(), copy: copy);

  /// The PDF bytes.
  Future<Uint8List> pdfBytes(
    A4Paper paper, {
    bool copy = false,
    A4Context? context,
  }) async =>
      (await document(paper, copy: copy, context: context)).save();

  Future<({File file, String caption, int pages})> _stage(
    A4Paper paper,
    bool copy,
  ) async {
    final c = await context();
    final doc = await document(paper, copy: copy, context: c);
    final bytes = await doc.save();
    final directory = await _ref.read(outputDirectoryProvider)();
    final file = await File(p.join(directory.path, fileNameOf(paper, copy: copy)))
        .writeAsBytes(bytes, flush: true);
    return (
      file: file,
      caption: _caption(paper, c.settings),
      pages: doc.document.pdfPageList.pages.length,
    );
  }

  /// Opens the system print dialog on the document. Returns false when the
  /// phone has no print service — the caller says so and the PDF can still
  /// be shared or saved.
  Future<bool> printDocument(A4Paper paper, {bool copy = false}) async {
    await ensureLicensedOutput(_ref);
    final staged = await _stage(paper, copy);
    return _bridge.printPdf(
      staged.file.path,
      staged.caption,
      pageCount: staged.pages,
    );
  }

  Future<void> sharePdf(A4Paper paper, {bool copy = false}) async {
    await ensureLicensedOutput(_ref);
    final staged = await _stage(paper, copy);
    await _bridge.shareFile(
      filePath: staged.file.path,
      mimeType: _pdfMime,
      text: staged.caption,
    );
  }

  /// Opens [package] on the chat of [internationalPhone] with the PDF
  /// attached. Returns false when the device cannot open the chat directly;
  /// the caller then falls back to [sharePdf].
  Future<bool> sendToWhatsApp(
    A4Paper paper, {
    required String package,
    required String internationalPhone,
    bool copy = false,
  }) async {
    await ensureLicensedOutput(_ref);
    final staged = await _stage(paper, copy);
    try {
      return await _bridge.sendToWhatsApp(
        package: package,
        internationalPhone: internationalPhone,
        filePath: staged.file.path,
        mimeType: _pdfMime,
        text: staged.caption,
      );
    } on OutputException {
      return false;
    }
  }

  /// Saves the PDF to Downloads/Souqi; returns the path to show the user.
  Future<String> savePdf(A4Paper paper, {bool copy = false}) async {
    await ensureLicensedOutput(_ref);
    final staged = await _stage(paper, copy);
    return _bridge.saveToDownloads(
      filePath: staged.file.path,
      fileName: fileNameOf(paper, copy: copy),
      mimeType: _pdfMime,
    );
  }
}

final a4OutputProvider = Provider<A4Output>(A4Output.new);

/// The line over the output buttons of a document that goes out as A4: the
/// preview under them is still the receipt strip, and this says so.
class A4OutputNotice extends StatelessWidget {
  const A4OutputNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        key: const ValueKey('a4-output-notice'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.description_outlined,
            size: 18,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context).a4OutputNotice,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}
