import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/sync/device_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice_settings.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../invoice/invoice_text.dart';
import '../invoice/invoice_view.dart';
import '../reports/report_device.dart';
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
      caption: (_) {
        final l10n = lookupAppLocalizations(Locale(language));
        return '${l10n.shxZTitle} '
            '${zPeriodText(l10n, report.from, report.to, language)}';
      },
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
