import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/features.dart';
import '../../core/format/region_format.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/daily_summary.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_output.dart';
import '../debts/report/report_providers.dart';
import '../invoice/invoice_providers.dart';
import '../invoice/output_messages.dart';
import '../reports/report_device.dart';
import '../security/admin_lock.dart';
import 'daily_summary_paper.dart';
import 'daily_summary_providers.dart';
import 'daily_summary_settings.dart';
import 'daily_summary_text.dart';

/// Opens the daily summary — behind the PIN when "PIN to open settings,
/// archive and statistics" is on: its figures are the statistics' own.
///
/// [fromNotice]: opened by a tap on the notification. It then shows the day
/// the notification told — the day of the last time the job was due — so a
/// tap the next morning opens last night's figures, not an empty new day.
Future<void> openDailySummary(
  BuildContext context, {
  bool fromNotice = false,
}) async {
  if (!featureOn(Feature.dailySummary)) return;
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await requireAdminAccess(
    context,
    permission: Permission.viewStatistics,
  )) {
    return;
  }
  DateTime? day;
  if (fromNotice) {
    try {
      final report = await container.read(debtReportSettingsProvider.future);
      day = summaryDayFor(container.read(clockProvider)(), report.minuteOfDay);
    } on Object {
      // Today, then.
    }
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => DailySummaryScreen(day: day)),
  );
}

/// An app-bar button that opens today's summary; nothing at all while the
/// feature is off.
class DailySummaryAction extends StatelessWidget {
  const DailySummaryAction({super.key});

  @override
  Widget build(BuildContext context) {
    if (!featureOn(Feature.dailySummary)) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('daily-summary-open'),
      tooltip: AppLocalizations.of(context).dailySummaryTitle,
      icon: const Icon(Icons.today_outlined),
      onPressed: () => openDailySummary(context),
    );
  }
}

/// THE DAILY SUMMARY of one day: sales, returns, net sales, the profit (while
/// the profit reports are on), expenses, the cash the drawer should hold,
/// new debt and payments collected, and the three best sellers — with the
/// day before and after one tap away, and "Share" as text or as a picture.
///
/// It only reads. Sharing opens the system share sheet: the owner chooses
/// WhatsApp and the chat; the app sends nothing by itself.
class DailySummaryScreen extends ConsumerStatefulWidget {
  const DailySummaryScreen({super.key, this.day});

  /// The day to open on; null = today.
  final DateTime? day;

  @override
  ConsumerState<DailySummaryScreen> createState() =>
      _DailySummaryScreenState();
}

enum _Share { text, image }

class _DailySummaryScreenState extends ConsumerState<DailySummaryScreen> {
  late DateTime _day;
  bool _sharing = false;

  DateTime get _today => localDayOf(ref.read(clockProvider)());

  @override
  void initState() {
    super.initState();
    _day = localDayOf(widget.day ?? ref.read(clockProvider)());
  }

  void _move(int days) => setState(
        () => _day = DateTime(_day.year, _day.month, _day.day + days),
      );

  Future<void> _share(_Share how, DailySummary summary) async {
    if (_sharing) return;
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final language = container.read(appLocaleProvider).languageCode;
    final debtOn = featureOn(Feature.debt);
    setState(() => _sharing = true);
    try {
      // ONE device's summary says whose it is (app 1.4.1).
      String? deviceLine;
      if (summary.deviceNo != null) {
        try {
          deviceLine = await container
              .read(reportDeviceLineProvider(ReportArea.dailySummary).future);
        } on Object {
          // The summary goes without the line.
        }
      }
      switch (how) {
        case _Share.text:
          var shop = '';
          try {
            final c = await container.read(invoiceRenderContextProvider.future);
            shop = c.settings.shopName;
          } on Object {
            // The text goes without the shop's name.
          }
          await container.read(nativeBridgeProvider).shareText(
                dailySummaryText(
                  l10n,
                  summary,
                  language: language,
                  debtOn: debtOn,
                  shopName: shop,
                  deviceLine: deviceLine,
                ),
              );
        case _Share.image:
          await container.read(ledgerPaperOutputProvider).shareImage(
                dailySummaryPaper(
                  summary,
                  language: language,
                  debtOn: debtOn,
                  deviceLine: deviceLine,
                ),
              );
      }
    } on OutputException catch (error) {
      if (mounted) showOutputError(context, ref, error);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final summary = ref.watch(dailySummaryProvider(_day));
    final today = _today;
    final isToday = _day == today;
    final loaded = summary.value;

    return AdminLockGate(
      title: l10n.dailySummaryTitle,
      permission: Permission.viewStatistics,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.dailySummaryTitle),
          actions: [
            PopupMenuButton<_Share>(
              key: const ValueKey('daily-summary-share'),
              tooltip: l10n.dailySummaryShare,
              icon: const Icon(Icons.share_outlined),
              enabled: loaded != null && !_sharing,
              onSelected: (how) => _share(how, loaded!),
              itemBuilder: (_) => [
                PopupMenuItem(
                  key: const ValueKey('daily-summary-share-text'),
                  value: _Share.text,
                  child: Text(l10n.dailySummaryShareText),
                ),
                PopupMenuItem(
                  key: const ValueKey('daily-summary-share-image'),
                  value: _Share.image,
                  child: Text(l10n.dailySummaryShareImage),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('daily-summary-previous'),
                    tooltip: l10n.dailySummaryPreviousDay,
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _move(-1),
                  ),
                  Expanded(
                    child: Text(
                      isToday
                          ? '${l10n.dailySummaryToday} · '
                              '${shortDateFormat(locale).format(_day)}'
                          : shortDateFormat(locale).format(_day),
                      key: const ValueKey('daily-summary-day'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('daily-summary-next'),
                    tooltip: l10n.dailySummaryNextDay,
                    icon: const Icon(Icons.chevron_right),
                    // Tomorrow has no summary yet.
                    onPressed: _day.isBefore(today) ? () => _move(1) : null,
                  ),
                ],
              ),
            ),
            // SEVERAL DEVICES (app 1.4.1): whose day — chosen on the main
            // device; a client is told it is its own.
            const ReportDeviceBar(
              area: ReportArea.dailySummary,
              padding: EdgeInsets.fromLTRB(12, 0, 12, 4),
            ),
            Expanded(
              child: summary.when(
                data: (data) => RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(dailySummaryProvider(_day));
                    await ref.read(dailySummaryProvider(_day).future);
                  },
                  child: DailySummaryBody(summary: data),
                ),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, stack) => LoadErrorView(e, stack),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The figures of [summary], block by block.
class DailySummaryBody extends ConsumerWidget {
  const DailySummaryBody({super.key, required this.summary});

  final DailySummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final language = ref.watch(appLocaleProvider).languageCode;
    final lines = SummaryLines(
      l10n,
      summary,
      language: language,
      debtOn: featureOn(Feature.debt),
    );
    final notes = [lines.margin, lines.coverage].whereType<String>().toList();
    final debts = lines.debts;
    final top = lines.topProducts;
    final shifts = lines.shifts;
    final alerts = lines.alerts;
    final cash = lines.expectedCash;

    return ListView(
      key: const ValueKey('daily-summary-body'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        if (summary.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l10n.dailySummaryNoSales,
              key: const ValueKey('daily-summary-empty'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        if (summary.archivedLeftOut)
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: ReportArchivedLeftOutNote(),
          ),
        _Block(
          keyName: 'daily-summary-sales',
          children: [
            for (final line in lines.sales) _Line(line),
            for (final note in notes) _Note(note),
            if (lines.expenses case final expenses?) _Line(expenses),
          ],
        ),
        _Block(
          keyName: 'daily-summary-cash',
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(cash.label, style: theme.textTheme.titleSmall),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: Text(
                cash.value,
                key: const ValueKey('daily-summary-expected-cash'),
                style: theme.textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            for (final line in lines.cashParts) _Line(line, small: true),
            _Note(
              featureOn(Feature.purchases)
                  ? l10n.dailySummaryCashHintSuppliers
                  : l10n.dailySummaryCashHint,
            ),
          ],
        ),
        if (debts.isNotEmpty)
          _Block(
            keyName: 'daily-summary-debts',
            title: l10n.dailySummaryDebts,
            children: [for (final line in debts) _Line(line)],
          ),
        // The shifts of the day (1.3.0): nothing while shifts are off.
        if (shifts.isNotEmpty)
          _Block(
            keyName: 'daily-summary-shifts',
            title: l10n.shiftsTitle,
            children: [
              for (final line in shifts) _Line(line, small: true),
              if (lines.shiftsTotal case final total?) _Line(total),
            ],
          ),
        // What the owner should look at (2.0.4).
        if (alerts.isNotEmpty)
          _Block(
            keyName: 'daily-summary-alerts',
            title: l10n.actAlertsTitle,
            children: [for (final alert in alerts) _Note(alert)],
          ),
        if (top.isNotEmpty)
          _Block(
            keyName: 'daily-summary-top',
            title: l10n.dailySummaryTopProducts,
            children: [for (final line in top) _Line(line)],
          ),
        // Stock (2.0.0): one line, and only while something is low.
        if (lines.lowStock case final low?)
          _Block(
            keyName: 'daily-summary-low-stock',
            children: [_Line(low)],
          ),
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.keyName, required this.children, this.title});

  final String keyName;
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return Card(
      key: ValueKey(keyName),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// "label ........ value": the label takes what is left of the line and
/// wraps; the value keeps to the end edge and wraps only when it must.
class _Line extends StatelessWidget {
  const _Line(this.line, {this.small = false});

  final SummaryLine line;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = small ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              line.label,
              style: small
                  ? label?.copyWith(color: theme.colorScheme.onSurfaceVariant)
                  : label,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              line.value,
              textAlign: TextAlign.end,
              style: label?.copyWith(
                fontWeight: small ? FontWeight.w500 : FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
