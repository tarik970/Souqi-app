import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/format/region_format.dart';
import '../../domain/models/daily_summary.dart';
import '../../domain/models/invoice_settings.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_output.dart';
import '../debts/debt_papers.dart';
import '../invoice/invoice_view.dart';
import 'daily_summary_text.dart';

/// THE DAILY SUMMARY AS A PICTURE — what "Share as image" hands to the share
/// sheet. Built on the frame of every paper of the app ([PaperFrame]: the
/// shop's header, its own font and colours, no text scaling), so it renders
/// the same off-screen as on a screen and carries whatever mark the frame
/// puts on a paper.
///
/// Worded in [language] — the APP language: the summary is the owner's, not
/// a customer's.
class DailySummaryView extends StatelessWidget {
  const DailySummaryView({
    super.key,
    required this.summary,
    required this.settings,
    required this.language,
    required this.debtOn,
    this.logo,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
    this.deviceLine,
  });

  final DailySummary summary;

  /// "Device: B · Counter 2" under the date, for ONE device's summary (app
  /// 1.4.1); null for the whole shop's.
  final String? deviceLine;

  /// The shop's paper settings (width, font size, header); their language
  /// is replaced by [language].
  final InvoiceSettings settings;
  final String language;
  final bool debtOn;
  final ui.Image? logo;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final l10n = lookupAppLocalizations(Locale(language));
    final lines =
        SummaryLines(l10n, summary, language: language, debtOn: debtOn);
    return PaperFrame(
      settings: settings.copyWith(language: language),
      logo: logo,
      padding: padding,
      isCopy: false,
      title: l10n.dailySummaryTitle,
      builder: (style) {
        final gap = style.gap;
        Widget pair(SummaryLine line, {TextStyle? value, TextStyle? label}) =>
            PaperPair(
              label: line.label,
              gap: gap,
              colon: false,
              labelStyle: label,
              value: Text(line.value, style: value, textAlign: TextAlign.end),
            );
        final debts = lines.debts;
        final top = lines.topProducts;
        final shifts = lines.shifts;
        return [
          Text(
            paperDate(summary.day, language: language),
            textAlign: TextAlign.center,
            // One left-to-right unit even on an Arabic paper.
            textDirection: TextDirection.ltr,
          ),
          if (deviceLine case final device?)
            Text(device, style: style.bold, textAlign: TextAlign.center),
          style.rule,
          for (final line in lines.sales) pair(line, value: style.bold),
          for (final note in [lines.margin, lines.coverage])
            if (note != null)
              Text(note, style: style.small, textAlign: TextAlign.end),
          if (lines.expenses case final expenses?)
            pair(expenses, value: style.bold),
          style.rule,
          pair(
            lines.expectedCash,
            label: style.bold,
            value: style.bold.copyWith(fontSize: style.base * 1.15),
          ),
          for (final line in lines.cashParts)
            pair(line, label: style.small, value: style.small),
          if (debts.isNotEmpty) ...[
            style.rule,
            for (final line in debts) pair(line, value: style.bold),
          ],
          if (shifts.isNotEmpty) ...[
            style.rule,
            Text(l10n.shiftsTitle, style: style.bold),
            for (final line in shifts) pair(line, label: style.small),
            if (lines.shiftsTotal case final total?)
              pair(total, label: style.bold, value: style.bold),
          ],
          if (lines.alerts case final alerts when alerts.isNotEmpty) ...[
            style.rule,
            Text(l10n.actAlertsTitle, style: style.bold),
            for (final alert in alerts) Text('• $alert'),
          ],
          if (top.isNotEmpty) ...[
            style.rule,
            Text(l10n.dailySummaryTopProducts, style: style.bold),
            for (final line in top) pair(line),
          ],
          if (lines.lowStock case final low?) ...[
            style.rule,
            pair(low, value: style.bold),
          ],
        ];
      },
    );
  }
}

/// The summary as a [LedgerPaper], so it goes through the one output
/// pipeline of the app (`LedgerPaperOutput.shareImage`): rendered off-screen
/// at the share width, staged in the app's output folder, handed to the
/// system share sheet — where the owner picks WhatsApp. The app sends
/// nothing by itself.
LedgerPaper dailySummaryPaper(
  DailySummary summary, {
  required String language,
  required bool debtOn,
  String? deviceLine,
}) {
  final day = summary.day;
  String two(int v) => v.toString().padLeft(2, '0');
  final l10n = lookupAppLocalizations(Locale(language));
  return LedgerPaper(
    fileName: 'summary-${day.year}${two(day.month)}${two(day.day)}',
    // In the app language whatever the invoice language is.
    caption: (_) =>
        '${l10n.dailySummaryTitle} ${paperDate(day, language: language)}',
    build: (c, {padding, required copy}) => DailySummaryView(
      summary: summary,
      settings: c.settings,
      language: language,
      debtOn: debtOn,
      logo: c.logo,
      padding: padding ?? const EdgeInsets.symmetric(vertical: 8),
      deviceLine: deviceLine,
    ),
  );
}
