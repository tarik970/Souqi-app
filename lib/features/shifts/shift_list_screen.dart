import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/shift_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/shift.dart';
import '../../domain/models/shift_z_report.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../reports/report_device.dart';
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'shift_detail_screen.dart';
import 'shift_providers.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';
import 'shift_z_report_screen.dart';

/// The periods the list offers (by the day a shift was OPENED).
enum ShiftPeriod { all, today, thisWeek, thisMonth, custom }

/// EVERY SHIFT, open and closed, newest first, with filters: the period,
/// open or closed, whose (a shop with users) and — on the main device —
/// which device's.
///
/// WHOSE SHIFTS ARE LISTED is the role's SCOPE for shifts (app 1.4.5,
/// [shiftReachProvider]): the whole shop's, this device's, or only one's
/// own — narrowed in the query, and said in one line above the list
/// ([ShiftReachBar]). (Until 1.4.4 the permission to manage shifts decided
/// it.) A user who sees only their own has no user filter.
///
/// A page of [ShiftRepository.pageSize] at a time; "Show more" continues
/// below the last one.
///
/// SEVERAL DEVICES IN ONE SHOP (app 1.4.1): the MAIN DEVICE lists the
/// shifts of every device — each row says whose — and can narrow the list
/// to one device; a CLIENT lists its own and says where the others are.
///
/// "Z report" (the app bar) adds up what the filters show: the period (the
/// whole list → today), the user and the device ([ShiftZReportScreen]).
///
/// EASY TO FIND (app 1.4.6): every closed shift has its own "Z report"
/// button ([ShiftReportScreen]), and on the main device of a shop with
/// other devices two buttons stand above the list — "Z report per device"
/// and "Z report for the whole shop".
class ShiftListScreen extends ConsumerStatefulWidget {
  const ShiftListScreen({super.key, this.initialOpen = false});

  /// Opens on the shifts that are still OPEN — from the home card's "Other
  /// open shifts".
  final bool initialOpen;

  @override
  ConsumerState<ShiftListScreen> createState() => _ShiftListScreenState();
}

class _ShiftListScreenState extends ConsumerState<ShiftListScreen> {
  ShiftPeriod _period = ShiftPeriod.all;
  DateRange? _custom;
  late bool? _open = widget.initialOpen ? true : null;

  /// Null = everyone (only a user whose role does not narrow the shifts to
  /// their own can choose).
  int? _userId;

  final List<Shift> _shifts = [];
  bool _loading = true;
  bool _more = false;
  Object? _error;
  StackTrace? _stack;

  /// Goes up with every new question: an answer to an older one is dropped.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  /// The user whose shifts are asked for: the scope's when the role narrows
  /// the list to one's own, else the one chosen in the filter (null =
  /// everyone).
  int? get _askedUser => ref.read(shiftReachProvider).userId ?? _userId;

  ShiftFilter _filter() {
    final now = ref.read(clockProvider)();
    final today = startOfDay(now);
    final range = switch (_period) {
      ShiftPeriod.all => null,
      ShiftPeriod.today => DateRange(today, startOfNextDay(today)),
      ShiftPeriod.thisWeek => DateRange(startOfWeek(now), startOfNextDay(today)),
      ShiftPeriod.thisMonth =>
        DateRange(startOfMonth(now), startOfNextDay(today)),
      ShiftPeriod.custom => _custom,
    };
    return ShiftFilter(
      from: range?.from,
      to: range?.to,
      userId: _askedUser,
      open: _open,
    );
  }

  /// The Z report of what the list shows: its period (the whole list →
  /// today), its user; the device is the one both screens share.
  Future<void> _openZReport() async {
    final period = switch (_period) {
      ShiftPeriod.all || ShiftPeriod.today => ZPeriod.today,
      ShiftPeriod.thisWeek => ZPeriod.thisWeek,
      ShiftPeriod.thisMonth => ZPeriod.thisMonth,
      ShiftPeriod.custom => _custom == null ? ZPeriod.today : ZPeriod.custom,
    };
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ShiftZReportScreen(
          period: period,
          custom: period == ZPeriod.custom ? _custom : null,
          userId: _userId,
        ),
      ),
    );
  }

  /// The main device's two ways in: the report of ONE device — the one the
  /// list is narrowed to, else this one; the others are a tap away at the
  /// top of the report — or of the whole shop. The list shows afterwards
  /// what it showed before.
  Future<void> _openShopZReport({required bool perDevice}) async {
    final choice =
        ref.read(reportDeviceChoiceProvider(ReportArea.shifts).notifier);
    final before = ref.read(reportDeviceChoiceProvider(ReportArea.shifts));
    choice.choose(perDevice ? before ?? DeviceGate.deviceNo : null);
    await _openZReport();
    if (mounted) choice.choose(before);
  }

  /// [quiet] (with [reset]): the same question again because something
  /// about a shift changed — here, or on another device whose rows have just
  /// arrived (app 1.4.5). What is on screen STAYS until the answer is
  /// there, and as many rows are asked for as are shown: nothing flickers,
  /// and whoever is reading far down the list stays where they are.
  Future<void> _load({required bool reset, bool quiet = false}) async {
    final generation = reset ? ++_generation : _generation;
    final filter = _filter();
    final keep = reset && quiet && _shifts.isNotEmpty;
    final beforeId = reset || _shifts.isEmpty ? null : _shifts.last.id;
    final limit = keep && _shifts.length > ShiftRepository.pageSize
        ? _shifts.length
        : ShiftRepository.pageSize;
    setState(() {
      _error = null;
      if (keep) return;
      _loading = true;
      if (reset) {
        _shifts.clear();
        _more = false;
      }
    });
    try {
      final page = await ref.read(shiftRepositoryProvider).list(
            from: filter.from,
            to: filter.to,
            userId: filter.userId,
            open: filter.open,
            beforeId: beforeId,
            limit: limit,
            // Null = every device (the main device, a device on its own);
            // the scope's device first.
            deviceNo: ref.read(shiftDeviceProvider),
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (keep) _shifts.clear();
        _shifts.addAll(page);
        _more = page.length >= limit;
        _loading = false;
      });
    } on Object catch (error, stack) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _stack = stack;
        _loading = false;
      });
    }
  }

  Future<void> _reload() => _load(reset: true);

  Future<void> _pickPeriod(ShiftPeriod period) async {
    if (period == ShiftPeriod.custom) {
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
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final words = screenWords(context, ref);
    final session = ref.watch(userSessionProvider);
    // Anything about a shift changed (closed, corrected — here or on
    // another device): asked again, without emptying the list meanwhile.
    ref.listen(
      shiftRevisionProvider,
      (_, _) => _load(reset: true, quiet: true),
    );
    // Another device was chosen on the main device, or the role's scope
    // changed (another user signed in; the role was edited on the main
    // device while this screen was open): asked again.
    ref
      ..listen(shiftDeviceProvider, (_, _) => _reload())
      ..listen(shiftReachProvider, (_, _) => _reload());
    final reach = ref.watch(shiftReachProvider);
    final pickUser = session.multiUser && reach.userId == null;
    // The main device of a shop with other devices says on every row
    // whose shift it is.
    final devices = DeviceGate.isHub
        ? ref.watch(shopDevicesProvider).value ?? const []
        : const <ShopDevice>[];
    final tellDevice = devices.length > 1;

    Widget chip(String key, String label, bool selected, VoidCallback tap) =>
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: ChoiceChip(
            key: ValueKey(key),
            label: Text(label),
            selected: selected,
            onSelected: (_) => tap(),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.shiftsTitle),
        actions: [
          TextButton.icon(
            key: const ValueKey('shift-list-z'),
            onPressed: _openZReport,
            icon: const Icon(Icons.summarize_outlined),
            label: Text(l10n.shxZTitle),
          ),
          const SizedBox(width: 4),
        ],
      ),
      // (A column upright; on a phone held sideways the filters and the two
      // report buttons scroll off with the list — app 1.4.6.)
      body: FoldingColumn(
        children: [
          // Each row scrolls sideways: the chips of a long language never
          // push one another off a small screen.
          SingleChildScrollView(
            key: const ValueKey('shift-filter-period'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                for (final (period, label) in [
                  (ShiftPeriod.all, l10n.periodAll),
                  (ShiftPeriod.today, l10n.periodToday),
                  (ShiftPeriod.thisWeek, l10n.periodThisWeek),
                  (ShiftPeriod.thisMonth, l10n.periodThisMonth),
                  (ShiftPeriod.custom, l10n.periodCustom),
                ])
                  chip(
                    'shift-period-${period.name}',
                    label,
                    _period == period,
                    () => _pickPeriod(period),
                  ),
              ],
            ),
          ),
          SingleChildScrollView(
            key: const ValueKey('shift-filter-status'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(
              children: [
                for (final (open, name, label) in [
                  (null, 'all', l10n.filterAll),
                  (true, 'open', l10n.shiftStatusOpen),
                  (false, 'closed', l10n.shiftStatusClosed),
                ])
                  chip('shift-status-$name', label, _open == open, () {
                    setState(() => _open = open);
                    _reload();
                  }),
              ],
            ),
          ),
          if (pickUser)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: DropdownButton<int>(
                key: const ValueKey('shift-filter-user'),
                // -1 = everyone: a dropdown has no null item.
                value: _userId ?? -1,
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
                onChanged: (value) {
                  setState(() => _userId = value == -1 ? null : value);
                  _reload();
                },
              ),
            ),
          const ShiftReachBar(),
          if (tellDevice && reach.isAll)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  for (final (perDevice, label) in [
                    (true, l10n.fixZPerDevice),
                    (false, l10n.fixZWholeShop),
                  ]) ...[
                    if (!perDevice) const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonal(
                        key: ValueKey(
                          perDevice ? 'shift-z-per-device' : 'shift-z-shop',
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () =>
                            _openShopZReport(perDevice: perDevice),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 4),
          Expanded(
            child: _error != null
                ? LoadErrorView(_error!, _stack)
                : _shifts.isEmpty
                    ? Center(
                        child: _loading
                            ? const CircularProgressIndicator()
                            : Text(
                                l10n.shiftListEmpty,
                                key: const ValueKey('shift-list-empty'),
                              ),
                      )
                    : ListView.builder(
                        key: const ValueKey('shift-list'),
                        padding: const EdgeInsets.only(bottom: 24),
                        itemCount: _shifts.length + (_more ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _shifts.length) {
                            return Padding(
                              padding: const EdgeInsets.all(12),
                              child: OutlinedButton(
                                key: const ValueKey('shift-list-more'),
                                onPressed: _loading
                                    ? null
                                    : () => _load(reset: false),
                                child: Text(l10n.loadMore),
                              ),
                            );
                          }
                          final shift = _shifts[index];
                          final closedAt = shift.closedAt;
                          final difference = shift.adjustedDifferenceBaseMinor;
                          final from = shiftMoment(shift.openedAt, words.language);
                          return ListTile(
                            key: ValueKey('shift-row-${shift.id}'),
                            title: Text(
                              '${words.number(shift)} · ${words.owner(shift)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (tellDevice)
                                  Text(
                                    reportDeviceLabelOf(
                                      l10n,
                                      devices,
                                      ZReport.deviceOf(shift),
                                    ),
                                    key: ValueKey(
                                      'shift-row-device-${shift.id}',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                Text(
                                  closedAt == null
                                      ? from
                                      : '$from — ${shiftSince(closedAt, shift.openedAt, words.language)}',
                                ),
                                Text(
                                  difference == null
                                      ? l10n.shiftStatusOpen
                                      : words.difference(
                                          difference,
                                          shift.baseCurrencyCode,
                                        ),
                                  key: ValueKey('shift-row-state-${shift.id}'),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: difference == null
                                        ? theme.colorScheme.onSurfaceVariant
                                        : differenceColor(context, difference),
                                  ),
                                ),
                                if (closedAt != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: OutlinedButton.icon(
                                      key: ValueKey('shift-row-z-${shift.id}'),
                                      onPressed: () =>
                                          openShiftReport(context, shift.id),
                                      icon: const Icon(
                                        Icons.summarize_outlined,
                                        size: 18,
                                      ),
                                      label: Text(l10n.shxZTitle),
                                    ),
                                  ),
                              ],
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    ShiftDetailScreen(shiftId: shift.id),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
