import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/shift_repository.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/shift.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../reports/report_device.dart';
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'shift_detail_screen.dart';
import 'shift_providers.dart';
import 'shift_text.dart';
import 'shift_widgets.dart';

/// The periods the list offers (by the day a shift was OPENED).
enum ShiftPeriod { all, today, thisWeek, thisMonth, custom }

/// EVERY SHIFT, newest first, with filters: the period, open or closed, and
/// — for a user who manages shifts — whose. In a shop with users, a user
/// without that permission sees only their own.
///
/// A page of [ShiftRepository.pageSize] at a time; "Show more" continues
/// below the last one.
///
/// SEVERAL DEVICES IN ONE SHOP (app 1.4.1): the MAIN DEVICE lists the
/// shifts of every device — each row says whose — and can narrow the list
/// to one device; a CLIENT lists its own and says where the others are.
class ShiftListScreen extends ConsumerStatefulWidget {
  const ShiftListScreen({super.key});

  @override
  ConsumerState<ShiftListScreen> createState() => _ShiftListScreenState();
}

class _ShiftListScreenState extends ConsumerState<ShiftListScreen> {
  ShiftPeriod _period = ShiftPeriod.all;
  DateRange? _custom;
  bool? _open;

  /// Null = everyone (only a user who manages shifts can choose).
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

  /// Whose shifts may be listed: everyone's for a user who manages shifts
  /// (and in a shop without users), one's own otherwise.
  bool get _seesAll {
    final session = ref.read(userSessionProvider);
    return session.allows(Permission.manageShifts);
  }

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
    final session = ref.read(userSessionProvider);
    return ShiftFilter(
      from: range?.from,
      to: range?.to,
      userId: _seesAll ? _userId : session.currentId,
      open: _open,
    );
  }

  Future<void> _load({required bool reset}) async {
    final generation = reset ? ++_generation : _generation;
    final filter = _filter();
    final beforeId = reset || _shifts.isEmpty ? null : _shifts.last.id;
    setState(() {
      _loading = true;
      _error = null;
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
            // Null = every device (the main device, a device on its own).
            deviceNo: ref.read(reportDeviceProvider(ReportArea.shifts)),
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _shifts.addAll(page);
        _more = page.length >= ShiftRepository.pageSize;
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
    // Anything about a shift changed (closed, corrected): asked again.
    ref.listen(shiftRevisionProvider, (_, _) => _reload());
    // Another device was chosen on the main device: asked again.
    ref.listen(reportDeviceProvider(ReportArea.shifts), (_, _) => _reload());
    final pickUser = session.multiUser && _seesAll;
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
      appBar: AppBar(title: Text(l10n.shiftsTitle)),
      body: Column(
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
          const ReportDeviceBar(
            area: ReportArea.shifts,
            padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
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
                                      int.tryParse(shift.openedDeviceId) ?? 0,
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
