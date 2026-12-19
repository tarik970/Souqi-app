import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../config/wholesale.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../a4/a4_layout.dart';
import '../a4/a4_output.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../invoice/invoice_text.dart';
import '../invoice/invoice_view.dart';
import '../reports/report_device.dart';
import 'shift_paper.dart';
import 'shift_text.dart';

/// THE Z REPORT OF SEVERAL SHIFTS ON THE RECEIPT STRIP (app 1.4.5): one
/// device's shifts of a day or a period added up, or the whole shop's with
/// each device's part and the shop's total.
///
/// It is the same paper as one shift's report ([ShiftReportView]) — the same
/// frame, the same words ([ShiftWords]), the same order of lines — so the
/// figures of a day's shift papers can be added up line by line against it.
/// The OWNER'S paper: worded in the APP language, like the shift report.
///
/// WHAT A PERSON MUST KNOW TO READ IT is printed on it: a shift counts on the
/// day it was OPENED, and a shift that is still open is listed and is in no
/// total.

/// What the paper needs beside the report itself: who and where, in words.
class ZReportHeader {
  const ZReportHeader({
    this.devices = const [],
    this.tellDevices = false,
    this.userName,
  });

  /// The shop's devices, for their names ("B · Counter 2").
  final List<ShopDevice> devices;

  /// The paper says which device (or "All devices") and, on a report of the
  /// whole shop, each device's part: on the main device and on a counter.
  /// A device on its own has no devices to tell apart — nothing is said.
  final bool tellDevices;

  /// The user the report was narrowed to; null = everybody's shifts.
  final String? userName;
}

/// The paper lists this many shifts; a longer period says how many more
/// there are — they are all in the totals.
const int zReportListedShifts = 100;

class ShiftZReportView extends StatelessWidget {
  const ShiftZReportView({
    super.key,
    required this.report,
    required this.header,
    required this.settings,
    required this.currencies,
    required this.language,
    this.logo,
    this.isCopy = false,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final ZReport report;
  final ZReportHeader header;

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
    final money = InvoiceMoney(
      currencies: currencies,
      display: settings.currencyDisplay,
      locale: language,
    );
    final words = ShiftWords(l10n, language: language, money: money.amount);
    final total = report.total;
    final deviceNo = report.deviceNo;
    final userName = header.userName?.trim() ?? '';
    // Each device's part: only on a report of several devices.
    final parts = header.tellDevices && deviceNo == null && report.devices.length > 1
        ? report.devices
        : const <ZDevice>[];
    final listed = report.shifts.take(zReportListedShifts).toList();
    final notListed = report.shifts.length - listed.length;

    String deviceName(int number) =>
        reportDeviceLabelOf(l10n, header.devices, number);

    return PaperFrame(
      settings: settings.copyWith(language: language),
      logo: logo,
      padding: padding,
      isCopy: isCopy,
      title: l10n.shxZTitle,
      builder: (style) {
        final gap = style.gap;
        Widget pair(ShiftLine line) => PaperPair(
              label: line.label,
              gap: gap,
              colon: false,
              labelStyle: line.strong ? style.bold : null,
              value: Text(
                line.value,
                style: line.strong ? style.bold : null,
                textAlign: TextAlign.end,
              ),
            );
        Widget field(String label, String value) => PaperPair(
              label: label,
              gap: gap,
              value: Text(value, textAlign: TextAlign.end),
            );
        Widget heading(String text) =>
            Text(text, style: style.bold, textAlign: TextAlign.center);
        Widget note(String text) =>
            Text(text, style: style.small, textAlign: TextAlign.center);

        return [
          field(
            l10n.a4PeriodLabel,
            zPeriodText(l10n, report.from, report.to, language),
          ),
          if (header.tellDevices)
            Text(
              deviceNo == null
                  ? l10n.reportDeviceAll
                  : l10n.reportDeviceLine(deviceName(deviceNo)),
              textAlign: TextAlign.center,
            ),
          if (userName.isNotEmpty) field(l10n.shiftReportUser, userName),
          for (final line in words.zCounts(total)) pair(line),
          note(l10n.shxZByOpening),
          if (report.isEmpty) ...[
            style.rule,
            heading(l10n.shxZEmpty),
          ],
          if (parts.isNotEmpty) ...[
            style.rule,
            heading(l10n.shxZByDevice),
            for (final part in parts) ...[
              SizedBox(height: gap),
              Text(deviceName(part.deviceNo), style: style.bold),
              for (final line in words.zDevice(part.totals)) pair(line),
            ],
            style.rule,
            heading(l10n.shxZShopTotal),
          ],
          for (final cash in total.cash) ...[
            if (parts.isEmpty || cash != total.cash.first) style.rule,
            if (total.cash.length > 1) heading(_currencyTitle(cash.currencyCode)),
            for (final line in words.zCash(cash)) pair(line),
          ],
          for (final base in total.base) ...[
            style.rule,
            if (total.base.length > 1) heading(_currencyTitle(base.currencyCode)),
            for (final line in words.zBase(base)) pair(line),
          ],
          if (listed.isNotEmpty) ...[
            style.rule,
            Text(l10n.shxZShiftList, style: style.bold),
            for (final shift in listed) ...[
              pair((
                label: '${words.number(shift)} · ${words.owner(shift)}',
                value: words.zShiftState(shift),
                strong: false,
              )),
              Text(
                [
                  if (parts.isNotEmpty)
                    deviceName(ZReport.deviceOf(shift)),
                  words.zShiftTimes(shift),
                ].join(' · '),
                style: style.small,
              ),
            ],
            if (notListed > 0)
              note(l10n.shxZNotListed(words.count(notListed))),
          ],
          if (total.openCount > 0) ...[
            style.rule,
            note(l10n.shxZOpenNote),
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

/// The A4 page lists this many shifts: a whole month of a shop with several
/// devices.
const int zReportA4ListedShifts = 500;

/// THE SAME Z REPORT ON A4 — for the office: each device's part as rows of
/// one table, the shop's drawers with one column per currency, the figures
/// in base currency, and every shift with its difference. The same words and
/// the same sums as the strip ([ShiftZReportView]).
pw.Document buildA4ZReport(
  ZReport report, {
  required ZReportHeader header,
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
  final total = report.total;
  final deviceNo = report.deviceNo;
  final userName = header.userName?.trim() ?? '';
  final parts =
      header.tellDevices && deviceNo == null && report.devices.length > 1
          ? report.devices
          : const <ZDevice>[];
  final listed = report.shifts.take(zReportA4ListedShifts).toList();
  final notListed = report.shifts.length - listed.length;

  String deviceName(int number) =>
      reportDeviceLabelOf(l10n, header.devices, number);
  pw.Widget end(String value, {bool bold = false}) =>
      kit.cellText(value, bold: bold, align: A4Align.end);

  /// One row per currency of a device's drawers; its name, its shifts and
  /// its sales stand in the first of them.
  List<List<pw.Widget>> deviceRows(ZDevice part) {
    final totals = part.totals;
    final sales = [
      for (final base in totals.base)
        words.money(base.summary.salesBaseMinor, base.currencyCode),
    ];
    final rows = totals.cash.length > sales.length
        ? totals.cash.length
        : sales.length;
    return [
      for (var i = 0; i < (rows == 0 ? 1 : rows); i++)
        [
          kit.cellText(i == 0 ? deviceName(part.deviceNo) : '', bold: true),
          end(i == 0 ? words.count(totals.closedCount) : ''),
          end(i == 0 ? words.count(totals.openCount) : ''),
          end(i < sales.length ? sales[i] : ''),
          if (i < totals.cash.length) ...[
            end(words.money(
              totals.cash[i].expectedMinor,
              totals.cash[i].currencyCode,
            )),
            end(words.money(
              totals.cash[i].countedMinor,
              totals.cash[i].currencyCode,
            )),
            end(
              words.difference(
                totals.cash[i].differenceMinor,
                totals.cash[i].currencyCode,
              ),
              bold: true,
            ),
          ] else ...[
            end(''),
            end(''),
            end(''),
          ],
        ],
    ];
  }

  return buildA4Document(
    kit,
    heading: l10n.shxZTitle,
    subheading: zPeriodText(l10n, report.from, report.to, language),
    meta: [
      for (final line in words.zCounts(total)) A4Field(line.label, line.value),
    ],
    party: [
      if (header.tellDevices)
        A4Field(
          l10n.shxZDevice,
          deviceNo == null ? l10n.reportDeviceAll : deviceName(deviceNo),
          bold: true,
        ),
      if (userName.isNotEmpty) A4Field(l10n.shiftReportUser, userName),
    ],
    copy: copy,
    signatures: false,
    body: [
      if (parts.isNotEmpty) ...[
        ...a4Section(
          kit,
          l10n.shxZByDevice,
          kit.table(
            [
              A4Column(l10n.shxZDevice, flex: 2.6),
              A4Column(l10n.shxZClosedShifts, flex: 1.3, align: A4Align.end),
              A4Column(l10n.shxZOpenShifts, flex: 1.2, align: A4Align.end),
              A4Column(l10n.dailySummarySales, flex: 2.3, align: A4Align.end),
              A4Column(l10n.shiftExpected, flex: 2.3, align: A4Align.end),
              A4Column(l10n.shiftCounted, flex: 2.3, align: A4Align.end),
              A4Column(l10n.shiftDifference, flex: 2.6, align: A4Align.end),
            ],
            [for (final part in parts) ...deviceRows(part)],
          ),
        ),
      ],
      if (total.cash.isNotEmpty)
        ...a4Section(
          kit,
          parts.isEmpty ? l10n.shxZClosedShifts : l10n.shxZShopTotal,
          a4DrawerTable(
            kit,
            words,
            [for (final cash in total.cash) cash.asShiftCash],
            adjustments: {
              for (final cash in total.cash)
                cash.currencyCode: cash.adjustmentMinor,
            },
          ),
        ),
      if (listed.isNotEmpty)
        ...a4Section(
          kit,
          l10n.shxZShiftList,
          kit.table(
            [
              A4Column(l10n.shiftsTitle, flex: 3),
              if (parts.isNotEmpty) A4Column(l10n.shxZDevice, flex: 2.4),
              A4Column(l10n.dateLabel, flex: 3.4),
              A4Column(l10n.shiftDifference, flex: 2.4, align: A4Align.end),
            ],
            [
              for (final shift in listed)
                [
                  kit.cellText(
                    '${words.number(shift)} · ${words.owner(shift)}',
                  ),
                  if (parts.isNotEmpty)
                    kit.cellText(deviceName(ZReport.deviceOf(shift))),
                  kit.cellText(words.zShiftTimes(shift)),
                  end(words.zShiftState(shift)),
                ],
            ],
          ),
        ),
    ],
    totalsWidth: 290,
    notes: [
      l10n.shxZByOpening,
      if (total.openCount > 0) l10n.shxZOpenNote,
      if (notListed > 0) l10n.shxZNotListed(words.count(notListed)),
    ],
    totals: [
      for (final base in total.base) ...[
        if (base != total.base.first) kit.rule(space: 2),
        for (final line in words.zBase(base))
          kit.pair(
            line.label,
            kit.text(line.value, bold: line.strong),
            bold: line.strong,
          ),
      ],
    ],
  );
}

/// The Z report as an A4 document, offered beside the strip while the A4
/// feature is on — like one shift's (`shiftReportA4Paper`).
A4Paper shiftZReportA4Paper(
  ZReport report, {
  required ZReportHeader header,
  required String language,
}) =>
    A4Paper(
      // Only names the family of the paper; the format setting is not asked.
      kind: DocumentKind.statement,
      fileName: zReportFileName(report),
      caption: (_) => _caption(report, language),
      build: (context, {required copy}) async => buildA4ZReport(
        report,
        header: header,
        context: context,
        language: language,
        copy: copy,
      ),
    );

String _caption(ZReport report, String language) {
  final l10n = lookupAppLocalizations(Locale(language));
  return '${l10n.shxZTitle} '
      '${zPeriodText(l10n, report.from, report.to, language)}';
}

String _two(int value) => value.toString().padLeft(2, '0');

String _day(DateTime day) => '${day.year}${_two(day.month)}${_two(day.day)}';

/// "z-report-20261125", "z-report-20261101-20261125", with "-d2" for one
/// device's.
String zReportFileName(ZReport report) {
  final last = DateTime(report.to.year, report.to.month, report.to.day - 1);
  final first = DateTime(report.from.year, report.from.month, report.from.day);
  final device = report.deviceNo == null ? '' : '-d${report.deviceNo}';
  return last.isAfter(first)
      ? 'z-report-${_day(first)}-${_day(last)}$device'
      : 'z-report-${_day(first)}$device';
}

/// The Z report as a [LedgerPaper]: it goes through the one output pipeline
/// of the app — the receipt printer (ESC/POS or TSPL, 58 or 80 mm), a picture
/// or a PDF of the strip for the share sheet.
LedgerPaper shiftZReportPaper(
  ZReport report, {
  required ZReportHeader header,
  required String language,
}) =>
    LedgerPaper(
      fileName: zReportFileName(report),
      // In the app language whatever the invoice language is.
      caption: (_) => _caption(report, language),
      build: (c, {padding, required copy}) => ShiftZReportView(
        report: report,
        header: header,
        settings: c.settings,
        currencies: c.currencies,
        language: language,
        logo: c.logo,
        isCopy: copy,
        padding: padding ?? const EdgeInsets.symmetric(vertical: 8),
      ),
    );
