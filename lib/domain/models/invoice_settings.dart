/// Everything that shapes a printed or shared invoice, as one immutable
/// value. Stored key-by-key in the `settings` table (see [SettingsKeys]);
/// nothing here is hard-coded per shop.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../config/wholesale.dart';
import '../../core/constants/settings_keys.dart';
import '../../core/printing/escpos.dart';
import '../../core/printing/print_geometry.dart';
import '../../core/printing/print_job.dart';
import '../../core/printing/printer_detect.dart';
import '../../core/printing/qr_bitmap.dart';
import '../../core/utils/normalize.dart';
import 'invoice_extras.dart';
import '../../core/l10n/languages.dart';
import 'legal_settings.dart';

/// What the main button does after a sale is saved.
enum OutputMode {
  print('PRINT'),
  share('SHARE'),
  both('BOTH');

  const OutputMode(this.db);

  final String db;

  static OutputMode fromDb(String? value) =>
      values.firstWhere((m) => m.db == value, orElse: () => OutputMode.print);

  bool get prints => this != OutputMode.share;
  bool get shares => this != OutputMode.print;
}

/// WHEN THE CASH DRAWER OPENS BY ITSELF (app 2.0.5). [none] = no drawer is
/// connected to the printer: no button, no question, nothing.
enum DrawerOpening {
  none(''),

  /// Only by hand ("Open the drawer").
  never('NEVER'),

  /// With every sale something was paid for on the spot.
  cash('CASH'),

  /// With every sale, one wholly on credit too.
  all('ALL');

  const DrawerOpening(this.db);

  final String db;

  static DrawerOpening fromDb(String? value) =>
      values.firstWhere((m) => m.db == value, orElse: () => DrawerOpening.none);

  /// Whether a sale opens it; [paidNow] = money changed hands.
  bool opensFor({required bool paidNow}) =>
      this == DrawerOpening.all || (this == DrawerOpening.cash && paidNow);
}

/// How a currency is written next to an amount.
enum CurrencyDisplay {
  symbol('SYMBOL'),
  code('CODE');

  const CurrencyDisplay(this.db);

  final String db;

  static CurrencyDisplay fromDb(String? value) => values
      .firstWhere((m) => m.db == value, orElse: () => CurrencyDisplay.symbol);
}

/// How the sold items are laid out on the thermal papers that carry item
/// lines (the invoice and the return). The db values are the
/// `invoice_items_layout` setting's, shared with the 1.0.x hotfix line.
enum InvoiceItemsLayout {
  /// Each item: its name, then "qty × price" and the line total. The
  /// default, and what every version before 1.0.3 printed.
  list('list'),

  /// A table: Item | Qty | Price | Total, with a header row and lines.
  table('table');

  const InvoiceItemsLayout(this.db);

  final String db;

  /// Anything unknown (a value from a later version) reads as [list].
  static InvoiceItemsLayout fromDb(String? value) => values
      .firstWhere((m) => m.db == value, orElse: () => InvoiceItemsLayout.list);
}

class InvoiceSettings {
  const InvoiceSettings({
    this.paperWidthMm = 80,
    this.printerDpi = 203,
    this.sideMarginMm = defaultSideMargin80Mm,
    this.printableDotsOverride,
    this.feedLines = 3,
    this.cutPaper = false,
    this.printerAddress,
    this.printerName,
    this.printerLanguages = const {},
    this.printerOffsets = const {},
    this.escPosImageMode = EscPosImageMode.gsV0,
    this.printChunkSize = 1024,
    this.printChunkDelayMs = 12,
    this.tsplOneIsBlack = false,
    this.keepPrinterConnected = false,
    this.cashDrawer = DrawerOpening.none,
    this.baseFontSize = 22,
    this.shopName = '',
    this.logoPng,
    this.headerText = '',
    this.footerText = '',
    this.language = 'ar',
    this.showItemCode = false,
    this.showUnit = true,
    this.showUnitPrice = true,
    this.showDateTime = true,
    this.showInvoiceNumber = true,
    this.showCustomerName = true,
    this.showCustomerPhone = true,
    this.showAccountNumber = true,
    this.maskAccountNumber = false,
    this.showPoweredBy = true,
    this.itemsLayout = InvoiceItemsLayout.list,
    this.showPaidAmount = true,
    this.showRemainingAmount = true,
    this.showPreviousBalance = false,
    this.showNewBalance = false,
    this.printCodeQr = false,
    this.codesOnSeparateSlips = false,
    this.currencyDisplay = CurrencyDisplay.symbol,
    this.extraCurrencies = const [],
    this.outputMode = OutputMode.print,
    this.shareWidthMm,
    this.defaultCountryCode = '963',
    this.paymentQrEnabled = false,
    this.paymentQrText = '',
    this.paymentQrPicture,
    this.paymentQrCaption,
    this.paymentQrNote = '',
    this.paymentQrWhen = PaymentQrWhen.always,
    this.paymentQrOnReceipts = false,
    this.paymentQrOnStatements = true,
    this.showContacts = false,
    this.contacts = const [],
    this.contactsPosition = ContactsPosition.header,
    this.trialNotice = false,
    this.demoNotice = false,
    this.showPriceLevel = false,
    this.showCashierName = false,
    this.invoiceFormat = DocumentFormat.thermal,
    this.returnFormat = DocumentFormat.thermal,
    this.receiptFormat = DocumentFormat.thermal,
    this.statementFormat = DocumentFormat.thermal,
    this.purchaseFormat = DocumentFormat.thermal,
    this.transferFormat = DocumentFormat.thermal,
    this.a4Notes = '',
    this.a4SignatureLines = true,
    this.legal = const LegalSettings(),
  });

  /// Legal & tax (app 1.1.1): the document titles, the legal footer, the
  /// shop's tax identity and the tax display. See
  /// lib/domain/models/legal_settings.dart.
  final LegalSettings legal;

  // Wholesale (app version 1.1.0).
  /// Print the name of the sale's price level on the invoice (only an
  /// invoice that has one). Shown and honoured only with price levels on.
  final bool showPriceLevel;

  // Users (app version 1.3.0).
  /// Print who sold — the cashier's name as it is stored on the invoice,
  /// return or receipt. Off by default; shown and honoured only in a shop
  /// with users (`printedCashierName`).
  final bool showCashierName;

  /// The STORED output format of each kind of document. What a document
  /// really goes out in also depends on the A4 feature being on: ask
  /// `usesA4` (lib/features/a4/a4_output.dart), not these fields.
  final DocumentFormat invoiceFormat;
  final DocumentFormat returnFormat;
  final DocumentFormat receiptFormat;
  final DocumentFormat statementFormat;

  /// Purchases, goods sent back, payments to a supplier and a supplier's
  /// statement (app 2.0.1): one choice for the four.
  final DocumentFormat purchaseFormat;
  final DocumentFormat transferFormat;

  /// The stored format of [kind].
  DocumentFormat formatOf(DocumentKind kind) => switch (kind) {
        DocumentKind.invoice => invoiceFormat,
        DocumentKind.saleReturn => returnFormat,
        DocumentKind.receipt => receiptFormat,
        DocumentKind.statement => statementFormat,
        DocumentKind.purchase => purchaseFormat,
        DocumentKind.transfer => transferFormat,
      };

  /// These settings with [kind] going out in [format].
  InvoiceSettings withFormat(DocumentKind kind, DocumentFormat format) =>
      switch (kind) {
        DocumentKind.invoice => copyWith(invoiceFormat: format),
        DocumentKind.saleReturn => copyWith(returnFormat: format),
        DocumentKind.receipt => copyWith(receiptFormat: format),
        DocumentKind.statement => copyWith(statementFormat: format),
        DocumentKind.purchase => copyWith(purchaseFormat: format),
        DocumentKind.transfer => copyWith(transferFormat: format),
      };

  /// Notes printed under the totals of every A4 invoice ('' = none).
  final String a4Notes;

  /// Print the "Received by" / "Seller" signature lines on A4 documents.
  final bool a4SignatureLines;

  // Paper and printer.
  final double paperWidthMm;
  final int printerDpi;
  final double sideMarginMm;

  /// "Advanced: printable width (dots)". Null = computed from the three
  /// values above.
  final int? printableDotsOverride;
  final int feedLines;
  final bool cutPaper;

  /// The remembered default printer (Bluetooth MAC address and its name).
  final String? printerAddress;
  final String? printerName;

  // Printer compatibility (the printer diagnostics screen).
  /// The command language of every printer chosen so far, by address. A
  /// printer that is not in here speaks ESC/POS.
  final Map<String, PrinterLanguage> printerLanguages;

  /// The calibration of every printer chosen so far, by address: how many
  /// dots its print is moved to the right (negative = left). A printer
  /// that is not in here prints where the defaults put it.
  final Map<String, int> printerOffsets;

  /// How the picture is sent to an ESC/POS printer.
  final EscPosImageMode escPosImageMode;

  /// Bytes written to the printer at a time, and the pause between two
  /// writes: a slow printer drops what arrives faster than it can take.
  final int printChunkSize;
  final int printChunkDelayMs;

  /// TSPL only: this printer's firmware burns a dot for a 1 bit (the
  /// convention is 0).
  final bool tsplOneIsBlack;

  /// Keep the Bluetooth connection open between print jobs. Off by
  /// default: a classic Bluetooth printer takes one phone at a time, and
  /// a connection kept open would lock every other phone out.
  final bool keepPrinterConnected;

  /// The cash drawer plugged into the printer, and when it opens by itself
  /// (app 2.0.5).
  final DrawerOpening cashDrawer;

  /// The app can open a drawer: one is connected, to a printer that has a
  /// command for it. (TSPL — label mode — has none.)
  bool get canOpenDrawer =>
      hasPrinter &&
      cashDrawer != DrawerOpening.none &&
      printerLanguage == PrinterLanguage.escPos;

  static const List<int> chunkSizes = [1024, 512, 256];
  static const List<int> chunkDelaysMs = [12, 30, 60];

  /// The language of the chosen printer.
  PrinterLanguage get printerLanguage =>
      printerLanguages[printerAddress] ?? PrinterLanguage.escPos;

  /// The language remembered for the printer at [address], if it was ever
  /// chosen before.
  PrinterLanguage languageOf(String address) =>
      printerLanguages[address] ?? PrinterLanguage.escPos;

  /// These settings with [language] remembered for the printer at
  /// [address] (default: the chosen printer; nothing changes without one).
  InvoiceSettings withPrinterLanguage(
    PrinterLanguage language, {
    String? address,
  }) {
    final target = address ?? printerAddress;
    if (target == null || target.isEmpty) return this;
    return copyWith(printerLanguages: {...printerLanguages, target: language});
  }

  /// Whether the language of the printer at [address] has been decided —
  /// found out from the printer, taken from its built-in profile, or chosen
  /// by hand. A printer that is not known yet is asked on the first
  /// connection (`InvoiceOutput.resolvePrinter`).
  bool knowsPrinter(String address) => printerLanguages.containsKey(address);

  /// The same for the chosen printer. True without one: nothing to find out.
  bool get printerLanguageKnown =>
      !hasPrinter || knowsPrinter(printerAddress!);

  /// These settings with what was found out about the printer at [address]
  /// (default: the chosen printer): its language, and — for a printer the
  /// app knows by name — the whole of its built-in profile.
  InvoiceSettings withDetection(PrinterDetection detection, {String? address}) {
    final profile = detection.profile;
    return profile != null
        ? withPrinterProfile(profile, address: address)
        : withPrinterLanguage(detection.language, address: address);
  }

  /// These settings with the built-in [profile] applied to the printer at
  /// [address] (default: the chosen printer): its language and position,
  /// and the paper and image width it prints complete with. The margin is
  /// the paper's default; the width is an explicit override only when the
  /// paper and margin do not already give it.
  InvoiceSettings withPrinterProfile(PrinterProfile profile, {String? address}) {
    final target = address ?? printerAddress;
    if (target == null || target.isEmpty) return this;
    final margin = defaultSideMarginFor(profile.paperWidthMm);
    final computed = computePrintableDots(
      paperWidthMm: profile.paperWidthMm,
      sideMarginMm: margin,
      dpi: profile.dpi,
    );
    return copyWith(
      paperWidthMm: profile.paperWidthMm,
      printerDpi: profile.dpi,
      sideMarginMm: margin,
      printableDotsOverride: () =>
          computed == profile.printableDots ? null : profile.printableDots,
      printerLanguages: {...printerLanguages, target: profile.language},
      printerOffsets: {
        ...printerOffsets,
        target: snapOffsetDots(profile.offsetDots),
      },
    );
  }

  /// The calibration offset of the chosen printer, in dots.
  int get printerOffsetDots => printerOffsets[printerAddress] ?? 0;

  /// These settings with the chosen printer's print moved to [dots] (made
  /// a valid offset first). Nothing changes without a printer.
  InvoiceSettings withPrinterOffset(int dots) {
    final target = printerAddress;
    if (target == null || target.isEmpty) return this;
    return copyWith(
      printerOffsets: {...printerOffsets, target: snapOffsetDots(dots)},
    );
  }

  /// What shapes the bytes of a print job for the chosen printer.
  PrintFormat get printFormat => printFormatFor(printerLanguage);

  /// The same for the chosen printer spoken to in [language] — what a
  /// diagnostics test of the OTHER language is built with. The head, and
  /// with it where the image sits, depends on the language.
  PrintFormat printFormatFor(PrinterLanguage language) => PrintFormat(
        language: language,
        imageMode: escPosImageMode,
        dpi: printerDpi,
        cut: cutPaper,
        tsplZeroIsBlack: !tsplOneIsBlack,
        offsetDots: printerOffsetDots,
        headDots: headDotsFor(language),
        paperWidthMm: paperWidthMm,
      );

  /// Dots of the print head a printer for this paper normally has.
  int get headDots => headDotsFor(printerLanguage);

  int headDotsFor(PrinterLanguage language) => standardHeadDots(
        paperWidthMm: paperWidthMm,
        dpi: printerDpi,
        labelPrinter: language == PrinterLanguage.tspl,
      );

  /// The image is wider than the print head can print.
  bool get widerThanHead => printableDots > headDots;

  /// These settings with the printable width brought down to [headDots]:
  /// back to the computed width when that fits, else an explicit override.
  InvoiceSettings fittedToHead() => copyWith(
        printableDotsOverride: () =>
            computedPrintableDots <= headDots ? null : headDots,
      );

  // Content.
  /// In printer dots: the invoice is laid out with one logical pixel per dot.
  final int baseFontSize;
  final String shopName;

  /// The logo as PNG bytes (a local, downscaled copy), or null.
  final Uint8List? logoPng;
  final String headerText;
  final String footerText;

  /// The INVOICE language ('ar' / 'en' / 'tr'), independent of the app
  /// language.
  final String language;
  final bool showItemCode;
  final bool showUnit;
  final bool showUnitPrice;
  final bool showDateTime;
  final bool showInvoiceNumber;
  final bool showCustomerName;
  final bool showCustomerPhone;
  final bool showAccountNumber;
  final bool maskAccountNumber;
  final bool showPoweredBy;

  /// List (default) or table — the invoice's and the return's item lines
  /// on the thermal papers (A4 is always a table).
  final InvoiceItemsLayout itemsLayout;

  // Debt lines (the debt ledger). Paid and remaining are printed only on a
  // sale that was not simply paid in full; the two balances only when the
  // invoice has a customer whose balance is not zero.
  final bool showPaidAmount;
  final bool showRemainingAmount;
  final bool showPreviousBalance;
  final bool showNewBalance;

  /// These settings with every debt line switched off — what the invoice is
  /// rendered with while the debt ledger feature is off, so that nothing of
  /// it reaches the paper, not even on an invoice saved while it was on.
  InvoiceSettings withoutDebtLines() => copyWith(
        showPaidAmount: false,
        showRemainingAmount: false,
        showPreviousBalance: false,
        showNewBalance: false,
      );

  /// Print a QR code of each sold card code under its digits.
  final bool printCodeQr;

  /// Print each sold card on its own slip after the invoice, with a feed
  /// (and a cut) between slips. Printer only: a shared image or PDF always
  /// holds the invoice and its cards together.
  final bool codesOnSeparateSlips;
  final CurrencyDisplay currencyDisplay;

  /// Up to two extra currencies the total is also shown in.
  final List<String> extraCurrencies;

  // Output and sharing.
  final OutputMode outputMode;

  /// Width the SHARED image is laid out for. Null = same as the paper.
  final double? shareWidthMm;
  final String defaultCountryCode;

  // The payment QR ("رمز الدفع"), printed after the totals.
  final bool paymentQrEnabled;

  /// What the shop's QR says, read out of its image: the code is drawn
  /// again from this text, sharp, at print time. '' when it could not be
  /// read and [paymentQrPicture] is used instead.
  final String paymentQrText;

  /// The fallback: the image itself, made black and white ("use the image
  /// as is"). Only used while [paymentQrText] is empty.
  final QrPicture? paymentQrPicture;

  /// The line above the code. Null = "Scan to pay" in the invoice
  /// language; '' = no line.
  final String? paymentQrCaption;

  /// The line under the code (bank name, account holder); '' = none.
  final String paymentQrNote;
  final PaymentQrWhen paymentQrWhen;
  final bool paymentQrOnReceipts;
  final bool paymentQrOnStatements;

  /// There is a code to print: switched on, and either text or a picture.
  bool get hasPaymentQr => paymentQrEnabled && hasPaymentQrContent;

  /// A code is stored, whether it is switched on or not.
  bool get hasPaymentQrContent =>
      paymentQrText.isNotEmpty || paymentQrPicture != null;

  // Contact numbers ("name: phone" lines).
  final bool showContacts;
  final List<InvoiceContact> contacts;
  final ContactsPosition contactsPosition;

  /// The lines to print — none while switched off.
  List<InvoiceContact> get printedContacts =>
      showContacts ? contacts : const [];

  /// Print the small "trial version" line. NOT a stored setting: it is set
  /// for rendering while the app runs on its trial (`LicenseStatus.isTrial`)
  /// and is in neither [fromMap] nor [toMap].
  final bool trialNotice;

  /// DEMO MODE: every paper carries the DEMO mark and the line "not a real
  /// document". NOT a stored setting, like [trialNotice]: it is set for
  /// rendering while a demo runs (`demoModeProvider`).
  final bool demoNotice;

  static const double paper80 = 80;
  static const double paper58 = 58;
  static const int minFontSize = 14;
  static const int maxFontSize = 40;
  static const int maxFeedLines = 10;

  bool get isRtl => isRtlLanguage(language);

  bool get hasPrinter => printerAddress != null && printerAddress!.isNotEmpty;

  /// Printable width from paper, margins and resolution — before any
  /// override.
  int get computedPrintableDots => computePrintableDots(
        paperWidthMm: paperWidthMm,
        sideMarginMm: sideMarginMm,
        dpi: printerDpi,
      );

  /// The width the printer image is rendered at, in dots.
  int get printableDots => printableDotsOverride == null
      ? computedPrintableDots
      : snapDots(printableDotsOverride!);

  /// The logical width the shared image is laid out at. Follows the printer
  /// width unless a share width is set; printer-only settings (feed, cut)
  /// never apply to a shared image.
  int get shareDots => shareWidthMm == null
      ? printableDots
      : computePrintableDots(
          paperWidthMm: shareWidthMm!,
          sideMarginMm: sideMarginMm,
          dpi: printerDpi,
        );

  /// Page width of a shared PDF.
  double get sharePageWidthMm => shareWidthMm ?? paperWidthMm;

  static double _mm(String? raw, double fallback) {
    if (raw == null) return fallback;
    final value = double.tryParse(normalizeDigits(raw.trim()));
    return value == null || !value.isFinite || value <= 0 ? fallback : value;
  }

  static bool _bool(String? raw) => raw == '1' || raw == 'true';

  /// Builds the settings from stored rows; missing keys take
  /// [SettingsKeys.defaults].
  factory InvoiceSettings.fromMap(Map<String, String> stored) {
    String get(String key) => stored[key] ?? SettingsKeys.defaults[key] ?? '';

    Uint8List? logo;
    final logoRaw = get(SettingsKeys.shopLogoBase64);
    if (logoRaw.isNotEmpty) {
      try {
        logo = base64Decode(logoRaw);
      } on FormatException {
        logo = null;
      }
    }

    var extras = const <String>[];
    try {
      final decoded = jsonDecode(get(SettingsKeys.extraTotalCurrencies));
      if (decoded is List) {
        extras = decoded.whereType<String>().toSet().take(2).toList();
      }
    } on FormatException {
      extras = const [];
    }

    var languages = const <String, PrinterLanguage>{};
    try {
      final decoded = jsonDecode(get(SettingsKeys.printerLanguages));
      if (decoded is Map) {
        languages = {
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String:
                  PrinterLanguage.fromDb(entry.value as String),
        };
      }
    } on FormatException {
      languages = const {};
    }
    var offsets = const <String, int>{};
    try {
      final decoded = jsonDecode(get(SettingsKeys.printerOffsets));
      if (decoded is Map) {
        offsets = {
          for (final entry in decoded.entries)
            if (entry.key is String && entry.value is int)
              entry.key as String: snapOffsetDots(entry.value as int),
        };
      }
    } on FormatException {
      offsets = const {};
    }
    final chunkSize = int.tryParse(get(SettingsKeys.printChunkSize));
    final chunkDelay = int.tryParse(get(SettingsKeys.printChunkDelayMs));

    final marginRaw = double.tryParse(get(SettingsKeys.sideMarginMm));
    final overrideRaw = int.tryParse(get(SettingsKeys.printableDotsOverride));
    final shareRaw = get(SettingsKeys.shareWidthMm);
    final printerAddress = get(SettingsKeys.printerMac);
    final printerName = get(SettingsKeys.printerName);
    final language = get(SettingsKeys.invoiceLanguage);

    QrPicture? qrPicture;
    final qrRaw = get(SettingsKeys.paymentQrImageBase64);
    if (qrRaw.isNotEmpty) {
      try {
        qrPicture = QrPicture.fromPng(base64Decode(qrRaw));
      } on FormatException {
        qrPicture = null;
      }
    }

    return InvoiceSettings(
      paperWidthMm: _mm(get(SettingsKeys.paperWidthMm), paper80),
      printerDpi: (int.tryParse(get(SettingsKeys.printerDpi)) ?? 203)
          .clamp(100, 600),
      sideMarginMm: marginRaw == null || !marginRaw.isFinite || marginRaw < 0
          ? defaultSideMargin80Mm
          : marginRaw,
      printableDotsOverride:
          overrideRaw == null || overrideRaw <= 0 ? null : overrideRaw,
      feedLines: (int.tryParse(get(SettingsKeys.feedLines)) ?? 3)
          .clamp(0, maxFeedLines),
      cutPaper: _bool(get(SettingsKeys.cutPaper)),
      printerAddress: printerAddress.isEmpty ? null : printerAddress,
      printerName: printerName.isEmpty ? null : printerName,
      printerLanguages: languages,
      printerOffsets: offsets,
      escPosImageMode:
          EscPosImageMode.fromDb(get(SettingsKeys.escPosImageMode)),
      printChunkSize: chunkSizes.contains(chunkSize) ? chunkSize! : 1024,
      printChunkDelayMs:
          chunkDelaysMs.contains(chunkDelay) ? chunkDelay! : 12,
      tsplOneIsBlack: _bool(get(SettingsKeys.tsplOneIsBlack)),
      keepPrinterConnected: _bool(get(SettingsKeys.keepPrinterConnected)),
      cashDrawer: DrawerOpening.fromDb(get(SettingsKeys.cashDrawer)),
      baseFontSize: (int.tryParse(get(SettingsKeys.baseFontSize)) ?? 22)
          .clamp(minFontSize, maxFontSize),
      shopName: get(SettingsKeys.shopName),
      logoPng: logo,
      headerText: get(SettingsKeys.headerText),
      footerText: get(SettingsKeys.footerText),
      language: normalizeLanguage(language),
      showItemCode: _bool(get(SettingsKeys.showItemCode)),
      showUnit: _bool(get(SettingsKeys.showUnit)),
      showUnitPrice: _bool(get(SettingsKeys.showUnitPrice)),
      showDateTime: _bool(get(SettingsKeys.showDateTime)),
      showInvoiceNumber: _bool(get(SettingsKeys.showInvoiceNumber)),
      showCustomerName: _bool(get(SettingsKeys.showCustomerName)),
      showCustomerPhone: _bool(get(SettingsKeys.showCustomerPhone)),
      showAccountNumber: _bool(get(SettingsKeys.showAccountNumber)),
      maskAccountNumber: _bool(get(SettingsKeys.maskAccountNumber)),
      showPoweredBy: _bool(get(SettingsKeys.showPoweredBy)),
      itemsLayout:
          InvoiceItemsLayout.fromDb(get(SettingsKeys.invoiceItemsLayout)),
      showPaidAmount: _bool(get(SettingsKeys.showPaidAmount)),
      showRemainingAmount: _bool(get(SettingsKeys.showRemainingAmount)),
      showPreviousBalance: _bool(get(SettingsKeys.showPreviousBalance)),
      showNewBalance: _bool(get(SettingsKeys.showNewBalance)),
      printCodeQr: _bool(get(SettingsKeys.printCodeQr)),
      codesOnSeparateSlips: _bool(get(SettingsKeys.codesOnSeparateSlips)),
      currencyDisplay:
          CurrencyDisplay.fromDb(get(SettingsKeys.currencyDisplay)),
      extraCurrencies: extras,
      outputMode: OutputMode.fromDb(get(SettingsKeys.outputMode)),
      shareWidthMm: shareRaw.isEmpty ? null : _mm(shareRaw, paper80),
      defaultCountryCode: get(SettingsKeys.defaultCountryCode),
      paymentQrEnabled: _bool(get(SettingsKeys.paymentQrEnabled)),
      paymentQrText: get(SettingsKeys.paymentQrText),
      paymentQrPicture: qrPicture,
      paymentQrCaption: stored[SettingsKeys.paymentQrCaption],
      paymentQrNote: get(SettingsKeys.paymentQrNote),
      paymentQrWhen: PaymentQrWhen.fromDb(get(SettingsKeys.paymentQrWhen)),
      paymentQrOnReceipts: _bool(get(SettingsKeys.paymentQrOnReceipts)),
      paymentQrOnStatements: _bool(get(SettingsKeys.paymentQrOnStatements)),
      showContacts: _bool(get(SettingsKeys.contactsEnabled)),
      contacts: InvoiceContact.listFromJson(get(SettingsKeys.contacts)),
      contactsPosition:
          ContactsPosition.fromDb(get(SettingsKeys.contactsPosition)),
      showPriceLevel: _bool(get(SettingsKeys.showPriceLevel)),
      showCashierName: _bool(get(SettingsKeys.showCashierName)),
      invoiceFormat: DocumentFormat.fromDb(get(SettingsKeys.docFormatInvoice)),
      returnFormat: DocumentFormat.fromDb(get(SettingsKeys.docFormatReturn)),
      receiptFormat: DocumentFormat.fromDb(get(SettingsKeys.docFormatReceipt)),
      statementFormat:
          DocumentFormat.fromDb(get(SettingsKeys.docFormatStatement)),
      purchaseFormat:
          DocumentFormat.fromDb(get(SettingsKeys.docFormatPurchase)),
      transferFormat:
          DocumentFormat.fromDb(get(SettingsKeys.docFormatTransfer)),
      a4Notes: get(SettingsKeys.a4Notes),
      a4SignatureLines: _bool(get(SettingsKeys.a4SignatureLines)),
      legal: LegalSettings.fromMap(stored),
    );
  }

  static String _mmText(double mm) =>
      mm == mm.roundToDouble() ? mm.toStringAsFixed(0) : '$mm';

  /// One row per setting, ready for the `settings` table.
  Map<String, String> toMap() => {
        SettingsKeys.paperWidthMm: _mmText(paperWidthMm),
        SettingsKeys.printerDpi: '$printerDpi',
        SettingsKeys.sideMarginMm: _mmText(sideMarginMm),
        SettingsKeys.printableDotsOverride:
            printableDotsOverride == null ? '' : '$printableDotsOverride',
        SettingsKeys.feedLines: '$feedLines',
        SettingsKeys.cutPaper: cutPaper ? '1' : '0',
        SettingsKeys.printerMac: printerAddress ?? '',
        SettingsKeys.printerName: printerName ?? '',
        SettingsKeys.printerOffsets: jsonEncode(printerOffsets),
        SettingsKeys.printerLanguages: jsonEncode({
          for (final entry in printerLanguages.entries)
            entry.key: entry.value.db,
        }),
        SettingsKeys.escPosImageMode: escPosImageMode.db,
        SettingsKeys.printChunkSize: '$printChunkSize',
        SettingsKeys.printChunkDelayMs: '$printChunkDelayMs',
        SettingsKeys.tsplOneIsBlack: tsplOneIsBlack ? '1' : '0',
        SettingsKeys.keepPrinterConnected: keepPrinterConnected ? '1' : '0',
        SettingsKeys.cashDrawer: cashDrawer.db,
        SettingsKeys.baseFontSize: '$baseFontSize',
        SettingsKeys.shopName: shopName,
        SettingsKeys.shopLogoBase64:
            logoPng == null ? '' : base64Encode(logoPng!),
        SettingsKeys.headerText: headerText,
        SettingsKeys.footerText: footerText,
        SettingsKeys.invoiceLanguage: language,
        SettingsKeys.showItemCode: showItemCode ? '1' : '0',
        SettingsKeys.showUnit: showUnit ? '1' : '0',
        SettingsKeys.showUnitPrice: showUnitPrice ? '1' : '0',
        SettingsKeys.showDateTime: showDateTime ? '1' : '0',
        SettingsKeys.showInvoiceNumber: showInvoiceNumber ? '1' : '0',
        SettingsKeys.showCustomerName: showCustomerName ? '1' : '0',
        SettingsKeys.showCustomerPhone: showCustomerPhone ? '1' : '0',
        SettingsKeys.showAccountNumber: showAccountNumber ? '1' : '0',
        SettingsKeys.maskAccountNumber: maskAccountNumber ? '1' : '0',
        SettingsKeys.showPoweredBy: showPoweredBy ? '1' : '0',
        SettingsKeys.invoiceItemsLayout: itemsLayout.db,
        SettingsKeys.showPaidAmount: showPaidAmount ? '1' : '0',
        SettingsKeys.showRemainingAmount: showRemainingAmount ? '1' : '0',
        SettingsKeys.showPreviousBalance: showPreviousBalance ? '1' : '0',
        SettingsKeys.showNewBalance: showNewBalance ? '1' : '0',
        SettingsKeys.printCodeQr: printCodeQr ? '1' : '0',
        SettingsKeys.codesOnSeparateSlips: codesOnSeparateSlips ? '1' : '0',
        SettingsKeys.currencyDisplay: currencyDisplay.db,
        SettingsKeys.extraTotalCurrencies: jsonEncode(extraCurrencies),
        SettingsKeys.outputMode: outputMode.db,
        SettingsKeys.shareWidthMm:
            shareWidthMm == null ? '' : _mmText(shareWidthMm!),
        SettingsKeys.defaultCountryCode: defaultCountryCode,
        SettingsKeys.paymentQrEnabled: paymentQrEnabled ? '1' : '0',
        SettingsKeys.paymentQrText: paymentQrText,
        SettingsKeys.paymentQrImageBase64: paymentQrPicture == null
            ? ''
            : base64Encode(paymentQrPicture!.png),
        // Left out while it was never set: the default line follows the
        // invoice language.
        SettingsKeys.paymentQrCaption: ?paymentQrCaption,
        SettingsKeys.paymentQrNote: paymentQrNote,
        SettingsKeys.paymentQrWhen: paymentQrWhen.db,
        SettingsKeys.paymentQrOnReceipts: paymentQrOnReceipts ? '1' : '0',
        SettingsKeys.paymentQrOnStatements: paymentQrOnStatements ? '1' : '0',
        SettingsKeys.contactsEnabled: showContacts ? '1' : '0',
        SettingsKeys.contacts: InvoiceContact.listToJson(contacts),
        SettingsKeys.contactsPosition: contactsPosition.db,
        SettingsKeys.showPriceLevel: showPriceLevel ? '1' : '0',
        SettingsKeys.showCashierName: showCashierName ? '1' : '0',
        SettingsKeys.docFormatInvoice: invoiceFormat.db,
        SettingsKeys.docFormatReturn: returnFormat.db,
        SettingsKeys.docFormatReceipt: receiptFormat.db,
        SettingsKeys.docFormatStatement: statementFormat.db,
        SettingsKeys.docFormatPurchase: purchaseFormat.db,
        SettingsKeys.docFormatTransfer: transferFormat.db,
        SettingsKeys.a4Notes: a4Notes,
        SettingsKeys.a4SignatureLines: a4SignatureLines ? '1' : '0',
        ...legal.toMap(),
      };

  InvoiceSettings copyWith({
    double? paperWidthMm,
    int? printerDpi,
    double? sideMarginMm,
    int? Function()? printableDotsOverride,
    int? feedLines,
    bool? cutPaper,
    String? Function()? printerAddress,
    String? Function()? printerName,
    Map<String, PrinterLanguage>? printerLanguages,
    Map<String, int>? printerOffsets,
    EscPosImageMode? escPosImageMode,
    int? printChunkSize,
    int? printChunkDelayMs,
    bool? tsplOneIsBlack,
    bool? keepPrinterConnected,
    DrawerOpening? cashDrawer,
    int? baseFontSize,
    String? shopName,
    Uint8List? Function()? logoPng,
    String? headerText,
    String? footerText,
    String? language,
    bool? showItemCode,
    bool? showUnit,
    bool? showUnitPrice,
    bool? showDateTime,
    bool? showInvoiceNumber,
    bool? showCustomerName,
    bool? showCustomerPhone,
    bool? showAccountNumber,
    bool? maskAccountNumber,
    bool? showPoweredBy,
    InvoiceItemsLayout? itemsLayout,
    bool? showPaidAmount,
    bool? showRemainingAmount,
    bool? showPreviousBalance,
    bool? showNewBalance,
    bool? printCodeQr,
    bool? codesOnSeparateSlips,
    CurrencyDisplay? currencyDisplay,
    List<String>? extraCurrencies,
    OutputMode? outputMode,
    double? Function()? shareWidthMm,
    String? defaultCountryCode,
    bool? paymentQrEnabled,
    String? paymentQrText,
    QrPicture? Function()? paymentQrPicture,
    String? paymentQrCaption,
    String? paymentQrNote,
    PaymentQrWhen? paymentQrWhen,
    bool? paymentQrOnReceipts,
    bool? paymentQrOnStatements,
    bool? showContacts,
    List<InvoiceContact>? contacts,
    ContactsPosition? contactsPosition,
    bool? trialNotice,
    bool? demoNotice,
    bool? showPriceLevel,
    bool? showCashierName,
    DocumentFormat? invoiceFormat,
    DocumentFormat? returnFormat,
    DocumentFormat? receiptFormat,
    DocumentFormat? statementFormat,
    DocumentFormat? purchaseFormat,
    DocumentFormat? transferFormat,
    String? a4Notes,
    bool? a4SignatureLines,
    LegalSettings? legal,
  }) {
    return InvoiceSettings(
      paperWidthMm: paperWidthMm ?? this.paperWidthMm,
      printerDpi: printerDpi ?? this.printerDpi,
      sideMarginMm: sideMarginMm ?? this.sideMarginMm,
      printableDotsOverride: printableDotsOverride != null
          ? printableDotsOverride()
          : this.printableDotsOverride,
      feedLines: feedLines ?? this.feedLines,
      cutPaper: cutPaper ?? this.cutPaper,
      printerAddress:
          printerAddress != null ? printerAddress() : this.printerAddress,
      printerName: printerName != null ? printerName() : this.printerName,
      printerLanguages: printerLanguages ?? this.printerLanguages,
      printerOffsets: printerOffsets ?? this.printerOffsets,
      escPosImageMode: escPosImageMode ?? this.escPosImageMode,
      printChunkSize: printChunkSize ?? this.printChunkSize,
      printChunkDelayMs: printChunkDelayMs ?? this.printChunkDelayMs,
      tsplOneIsBlack: tsplOneIsBlack ?? this.tsplOneIsBlack,
      keepPrinterConnected: keepPrinterConnected ?? this.keepPrinterConnected,
      cashDrawer: cashDrawer ?? this.cashDrawer,
      baseFontSize: baseFontSize ?? this.baseFontSize,
      shopName: shopName ?? this.shopName,
      logoPng: logoPng != null ? logoPng() : this.logoPng,
      headerText: headerText ?? this.headerText,
      footerText: footerText ?? this.footerText,
      language: language ?? this.language,
      showItemCode: showItemCode ?? this.showItemCode,
      showUnit: showUnit ?? this.showUnit,
      showUnitPrice: showUnitPrice ?? this.showUnitPrice,
      showDateTime: showDateTime ?? this.showDateTime,
      showInvoiceNumber: showInvoiceNumber ?? this.showInvoiceNumber,
      showCustomerName: showCustomerName ?? this.showCustomerName,
      showCustomerPhone: showCustomerPhone ?? this.showCustomerPhone,
      showAccountNumber: showAccountNumber ?? this.showAccountNumber,
      maskAccountNumber: maskAccountNumber ?? this.maskAccountNumber,
      showPoweredBy: showPoweredBy ?? this.showPoweredBy,
      itemsLayout: itemsLayout ?? this.itemsLayout,
      showPaidAmount: showPaidAmount ?? this.showPaidAmount,
      showRemainingAmount: showRemainingAmount ?? this.showRemainingAmount,
      showPreviousBalance: showPreviousBalance ?? this.showPreviousBalance,
      showNewBalance: showNewBalance ?? this.showNewBalance,
      printCodeQr: printCodeQr ?? this.printCodeQr,
      codesOnSeparateSlips: codesOnSeparateSlips ?? this.codesOnSeparateSlips,
      currencyDisplay: currencyDisplay ?? this.currencyDisplay,
      extraCurrencies: extraCurrencies ?? this.extraCurrencies,
      outputMode: outputMode ?? this.outputMode,
      shareWidthMm: shareWidthMm != null ? shareWidthMm() : this.shareWidthMm,
      defaultCountryCode: defaultCountryCode ?? this.defaultCountryCode,
      paymentQrEnabled: paymentQrEnabled ?? this.paymentQrEnabled,
      paymentQrText: paymentQrText ?? this.paymentQrText,
      paymentQrPicture:
          paymentQrPicture != null ? paymentQrPicture() : this.paymentQrPicture,
      paymentQrCaption: paymentQrCaption ?? this.paymentQrCaption,
      paymentQrNote: paymentQrNote ?? this.paymentQrNote,
      paymentQrWhen: paymentQrWhen ?? this.paymentQrWhen,
      paymentQrOnReceipts: paymentQrOnReceipts ?? this.paymentQrOnReceipts,
      paymentQrOnStatements:
          paymentQrOnStatements ?? this.paymentQrOnStatements,
      showContacts: showContacts ?? this.showContacts,
      contacts: contacts ?? this.contacts,
      contactsPosition: contactsPosition ?? this.contactsPosition,
      trialNotice: trialNotice ?? this.trialNotice,
      demoNotice: demoNotice ?? this.demoNotice,
      showPriceLevel: showPriceLevel ?? this.showPriceLevel,
      showCashierName: showCashierName ?? this.showCashierName,
      invoiceFormat: invoiceFormat ?? this.invoiceFormat,
      returnFormat: returnFormat ?? this.returnFormat,
      receiptFormat: receiptFormat ?? this.receiptFormat,
      statementFormat: statementFormat ?? this.statementFormat,
      purchaseFormat: purchaseFormat ?? this.purchaseFormat,
      transferFormat: transferFormat ?? this.transferFormat,
      a4Notes: a4Notes ?? this.a4Notes,
      a4SignatureLines: a4SignatureLines ?? this.a4SignatureLines,
      legal: legal ?? this.legal,
    );
  }
}
