import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_output.dart';
import '../invoice/invoice_providers.dart';
import '../reports/report_device.dart';
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'shift_detail_screen.dart';
import 'shift_providers.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';
import 'shift_z_paper.dart';

/// The periods a Z report offers (by the day a shift was OPENED).
enum ZPeriod { today, yesterday, thisWeek, thisMonth, custom }

/// THE Z REPORT OF A DAY OR A PERIOD (app 1.4.5): the shifts of one device
/// added up, or the whole shop's with each device's part and the shop's
/// total — on the screen, on the receipt printer and to share.
///
/// WHICH SHIFTS: the ones OPENED in the period; of the device chosen on the
/// main device (all of them unless one is chosen), a counter's own on a
/// counter; one user's when one is chosen — and never more than the role's
/// scope for shifts allows ([shiftReachProvider]): a user who sees only
/// their own shifts gets the report of their own shifts.
///
/// WHAT IS ADDED UP: closed shifts only — see `ZReport`. A shift still open
/// is listed and said to be in no total.
///
/// Opened from the list of shifts with the filters it shows.
class ShiftZReportScreen extends ConsumerStatefulWidget {
  const ShiftZReportScreen({
    super.key,
    this.period = ZPeriod.today,
    this.custom,
    this.userId,
  });

  final ZPeriod period;

  /// The dates of [ZPeriod.custom].
  final DateRange? custom;

  /// The user the list was narrowed to; null = everyone.
  final int? userId;

  @override
  ConsumerState<ShiftZReportScreen> createState() => _ShiftZReportScreenState();
}

class _ShiftZReportScreenState extends ConsumerState<ShiftZReportScreen> {
  late ZPeriod _period =
      widget.period == ZPeriod.custom && widget.custom == null
          ? ZPeriod.today
          : widget.period;
  late DateRange? _custom = widget.custom;
  late int? _userId = widget.userId;

  DateRange _range(DateTime now) {
    final today = startOfDay(now);
    final tomorrow = startOfNextDay(today);
    return switch (_period) {
      ZPeriod.today => DateRange(today, tomorrow),
      ZPeriod.yesterday =>
        DateRange(DateTime(today.year, today.month, today.day - 1), today),
      ZPeriod.thisWeek => DateRange(startOfWeek(now), tomorrow),
      ZPeriod.thisMonth => DateRange(startOfMonth(now), tomorrow),
      ZPeriod.custom => _custom ?? DateRange(today, tomorrow),
    };
  }

  Future<void> _pickPeriod(ZPeriod period) async {
    if (period == ZPeriod.custom) {
      final now = ref.read(clockProvider)();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(now.year - 10),
        lastDate: DateTime(now.year, now.month, now.day),
      );
      if (picked == null || !mounted) return;
      _custom = customRange(picked.start, picked.end);
    }
    setState(() => _period = period);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(userSessionProvider);
    final reach = ref.watch(shiftReachProvider);
    final pickUser = session.multiUser && reach.userId == null;
    // Only a user the filter can show: what the dropdown says is what the
    // report is of.
    final chosen = pickUser && session.users.any((user) => user.id == _userId)
        ? _userId
        : null;
    final userId = reach.userId ?? chosen;
    final range = _range(ref.watch(clockProvider)());
    final query = ZQuery(
      from: range.from,
      to: range.to,
      userId: userId,
      deviceNo: ref.watch(shiftDeviceProvider),
    );
    final loaded = ref.watch(shiftZReportProvider(query));

    Widget chip(ZPeriod period, String label) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: ChoiceChip(
            key: ValueKey('z-period-${period.name}'),
            label: Text(label),
            selected: _period == period,
            onSelected: (_) => _pickPeriod(period),
          ),
        );

    // One list for the filters and the report: on a small screen, and with
    // the phone on its side, everything scrolls and nothing is squeezed.
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shxZTitle)),
      body: ListView(
        key: const ValueKey('z-report'),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SingleChildScrollView(
            key: const ValueKey('z-filter-period'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                chip(ZPeriod.today, l10n.periodToday),
                chip(ZPeriod.yesterday, l10n.periodYesterday),
                chip(ZPeriod.thisWeek, l10n.periodThisWeek),
                chip(ZPeriod.thisMonth, l10n.periodThisMonth),
                chip(ZPeriod.custom, l10n.periodCustom),
              ],
            ),
          ),
          if (pickUser)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: DropdownButton<int>(
                key: const ValueKey('z-filter-user'),
                // -1 = everyone: a dropdown has no null item.
                value: chosen ?? -1,
                isExpanded: true,
                items: [
                  DropdownMenuItem(
                    value: -1,
                    child: Text(l10n.shiftFilterEveryone),
                  ),
                  for (final user in session.users)
                    DropdownMenuItem(
                      value: user.id,
                      child: Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _userId = value == -1 ? null : value),
              ),
            ),
          const ShiftReachBar(),
          const SizedBox(height: 4),
          loaded.when(
            skipLoadingOnReload: true,
            loading: () => const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, stack) => SizedBox(
              height: 320,
              child: LoadErrorView(e, stack),
            ),
            data: (report) => _Report(
              report: report,
              userName: userId == null ? null : _nameOf(session, report, userId),
            ),
          ),
        ],
      ),
    );
  }

  /// The name of the user a report was narrowed to: as the shop calls them
  /// today, or as their shifts wrote it down.
  String? _nameOf(UserSession session, ZReport report, int userId) {
    for (final user in session.users) {
      if (user.id == userId) return user.name;
    }
    for (final shift in report.shifts) {
      final name = shift.userName?.trim() ?? '';
      if (name.isNotEmpty) return name;
    }
    return null;
  }
}

class _Report extends ConsumerWidget {
  const _Report({required this.report, this.userName});

  final ZReport report;
  final String? userName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = screenWords(context, ref);
    final language = words.language;
    final currencies = ref.watch(shiftCurrencyTableProvider);
    final devices = DeviceGate.isPaired
        ? ref.watch(shopDevicesProvider).value ?? const <ShopDevice>[]
        : const <ShopDevice>[];
    // A counter always says whose figures these are; the main device once
    // the shop has another device; a device on its own never.
    final tellDevices =
        DeviceGate.isClient || (DeviceGate.isHub && devices.length > 1);
    final header = ZReportHeader(
      devices: devices,
      tellDevices: tellDevices,
      userName: userName,
    );
    final total = report.total;
    final deviceNo = report.deviceNo;
    final parts = tellDevices && deviceNo == null && report.devices.length > 1
        ? report.devices
        : const <ZDevice>[];
    final listed = report.shifts.take(zReportListedShifts).toList();
    final notListed = report.shifts.length - listed.length;
    final render = ref.watch(invoiceRenderContextProvider).value;
    final paper = report.isEmpty
        ? null
        : shiftZReportPaper(report, header: header, language: language);
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final name = userName?.trim() ?? '';

    String deviceName(int number) => reportDeviceLabelOf(l10n, devices, number);

    /// The lines an eye (and a test) looks for carry a key.
    Key? lineKey(ShiftLine line, String code) {
      final what = line.label == l10n.shiftExpected
          ? 'expected'
          : line.label == l10n.shiftCounted
              ? 'counted'
              : line.label == l10n.shiftDifference
                  ? 'difference'
                  : line.label == l10n.dailySummarySales
                      ? 'sales'
                      : line.label == l10n.shiftTotalDifference
                          ? 'total-difference'
                          : null;
      return what == null ? null : ValueKey('z-$what-$code');
    }

    Color? lineColor(ShiftLine line, int difference) =>
        line.strong && line.label != l10n.shiftExpected
            ? differenceColor(context, difference)
            : null;

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
          child: Text(text, style: theme.textTheme.titleMedium),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ShiftBlock(
            key: const ValueKey('z-header'),
            children: [
              ShiftLineRow((
                label: l10n.a4PeriodLabel,
                value: zPeriodText(l10n, report.from, report.to, language),
                strong: true,
              )),
              if (tellDevices)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                  child: Text(
                    deviceNo == null
                        ? l10n.reportDeviceAll
                        : l10n.reportDeviceLine(deviceName(deviceNo)),
                    key: const ValueKey('z-device'),
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              if (name.isNotEmpty)
                ShiftLineRow(
                  (label: l10n.shiftReportUser, value: name, strong: false),
                  key: const ValueKey('z-user'),
                ),
              for (final line in words.zCounts(total))
                ShiftLineRow(
                  line,
                  key: ValueKey(
                    line.label == l10n.shxZClosedShifts
                        ? 'z-closed-count'
                        : 'z-open-count',
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  l10n.shxZByOpening,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (total.openCount > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    l10n.shxZOpenNote,
                    key: const ValueKey('z-open-note'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          if (report.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                l10n.shxZEmpty,
                key: const ValueKey('z-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          if (parts.isNotEmpty) ...[
            heading(l10n.shxZByDevice),
            for (final part in parts)
              ShiftBlock(
                key: ValueKey('z-device-${part.deviceNo}'),
                title: deviceName(part.deviceNo),
                children: [
                  for (final line in words.zDevice(part.totals))
                    ShiftLineRow(line),
                ],
              ),
            heading(l10n.shxZShopTotal),
          ],
          for (final cash in total.cash)
            ShiftBlock(
              key: ValueKey('z-cash-${cash.currencyCode}'),
              title: currencyTitle(currencies, cash.currencyCode, language),
              children: [
                for (final line in words.zCash(cash))
                  ShiftLineRow(
                    line,
                    key: lineKey(line, cash.currencyCode),
                    color: lineColor(
                      line,
                      line.label == l10n.shiftAdjustedDifference
                          ? cash.adjustedDifferenceMinor
                          : cash.differenceMinor,
                    ),
                  ),
              ],
            ),
          for (final base in total.base)
            ShiftBlock(
              key: ValueKey('z-base-${base.currencyCode}'),
              children: [
                for (final line in words.zBase(base))
                  ShiftLineRow(
                    line,
                    key: lineKey(line, base.currencyCode),
                    color: lineColor(
                      line,
                      line.label == l10n.shiftAdjustedDifference
                          ? base.adjustedDifferenceBaseMinor
                          : base.differenceBaseMinor,
                    ),
                  ),
              ],
            ),
          if (paper != null) ...[
            const SizedBox(height: 8),
            PaperActions(paper: paper),
            if (featureOn(Feature.a4)) ...[
              const SizedBox(height: 12),
              ShiftA4Actions(
                paper: shiftZReportA4Paper(
                  report,
                  header: header,
                  language: language,
                ),
              ),
            ],
          ],
          if (listed.isNotEmpty)
            ShiftBlock(
              key: const ValueKey('z-shifts'),
              title: l10n.shxZShiftList,
              children: [
                for (final shift in listed)
                  ListTile(
                    key: ValueKey('z-shift-${shift.id}'),
                    dense: true,
                    title: Text(
                      '${words.number(shift)} · ${words.owner(shift)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (parts.isNotEmpty)
                          Text(
                            deviceName(ZReport.deviceOf(shift)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        Text(words.zShiftTimes(shift)),
                        Text(
                          words.zShiftState(shift),
                          key: ValueKey('z-shift-state-${shift.id}'),
                          style: muted?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: differenceColor(
                              context,
                              shift.adjustedDifferenceBaseMinor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ShiftDetailScreen(shiftId: shift.id),
                      ),
                    ),
                  ),
                if (notListed > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Text(
                      l10n.shxZNotListed(words.count(notListed)),
                      key: const ValueKey('z-not-listed'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          if (paper != null && render != null) ...[
            const SizedBox(height: 16),
            LedgerPaperPreview(
              key: const ValueKey('z-report-preview'),
              paper: paper,
              context_: render,
            ),
          ],
        ],
      ),
    );
  }
}
