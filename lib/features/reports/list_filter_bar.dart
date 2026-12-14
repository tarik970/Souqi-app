import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/providers.dart';
import '../../data/repositories/list_filter.dart';
import '../../data/sync/device_repository.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../sync/sync_providers.dart';
import '../users/user_session.dart';
import 'report_device.dart';

/// LISTS THAT SAY WHO AND WHERE (app 1.4.5) — the invoices, the voided
/// ones, the returns, a customer's ledger, the expenses.
///
/// THREE THINGS decide what such a list shows, and they are put together in
/// ONE place ([listWho]):
///
/// - THE SCOPE of whoever is signed in (`UserSession.listScope`): the whole
///   shop, only the device they work on, or only what they recorded
///   themselves. It is not a choice of the screen and nothing on the screen
///   widens it.
/// - THE DEVICE chosen in the bar — only on the MAIN DEVICE of a shop with
///   several devices, and only for a user who sees the whole shop. A counter
///   lists what it holds: there is nothing to choose there.
/// - THE USER chosen in the bar — only in a shop with users, and not for a
///   user who sees only their own rows.
///
/// The DATES stay with each list's own period control.
///
/// A SHOP WITH ONE DEVICE AND NO USERS gets nothing of this: no bar, no
/// extra line on a row, and every query as it always was.
ListFilter listWho(
  ListScope scope, {
  required bool multiUser,
  ListFilter chosen = ListFilter.none,
}) {
  final int? deviceNo;
  if (scope.thisDeviceOnly) {
    // (A device on its own has nobody else's rows to leave out.)
    deviceNo = DeviceGate.isPaired ? DeviceGate.deviceNo : null;
  } else {
    deviceNo = offersDeviceFilter(scope) ? chosen.deviceNo : null;
  }
  return ListFilter(
    deviceNo: deviceNo,
    userId: scope.userId ?? (multiUser ? chosen.userId : null),
  );
}

/// Whether a list may be narrowed to one device by whoever has [scope]:
/// on the main device, by a user who sees the whole shop.
bool offersDeviceFilter(ListScope scope) => DeviceGate.isHub && scope.isAll;

/// Whether a list may be narrowed to one user: a shop with users, and not
/// somebody who sees only their own rows anyway.
bool offersUserFilter(ListScope scope, {required bool multiUser}) =>
    multiUser && scope.userId == null;

/// What the list of an area runs with for a choice of its bar — see
/// [listWho]. The key is (the area, what the bar chose).
final listWhoProvider =
    Provider.family<ListFilter, (ScopeArea, ListFilter)>((ref, key) {
  final (area, chosen) = key;
  return listWho(
    ref.watch(listScopeProvider(area)),
    multiUser: ref.watch(multiUserProvider),
    chosen: chosen,
  );
});

/// The users a list's bar offers: the shop's users, and a removed one while
/// rows of [table] are still theirs.
final listUsersProvider =
    FutureProvider.autoDispose.family<List<ListUser>, String>(
  (ref, table) => listUsersOf(ref.watch(databaseProvider).db, table),
);

/// One user by id, as a filter names them — read only for a user who is
/// chosen in a bar and not among [listUsersProvider] of the list on screen.
final listUserProvider = FutureProvider.autoDispose.family<ListUser?, int>(
  (ref, id) => listUserById(ref.watch(databaseProvider).db, id),
);

/// WHAT A ROW SAYS ABOUT WHO RECORDED IT AND WHERE.
///
/// The DEVICE is said only in a shop that has (or had) a second device —
/// by its prefix ("B") when it has one, else by its name; the USER only in
/// a shop with users. Otherwise a row says nothing more than it always did.
class WhoWhere {
  const WhoWhere({this.devices, this.users = false});

  /// Nothing to say: one device, no users.
  static const WhoWhere nothing = WhoWhere();

  /// The shop's devices; null = rows do not say the device.
  final List<ShopDevice>? devices;

  /// Rows say who recorded them.
  final bool users;

  /// How the device [deviceNo] is called on a row, or null when rows do not
  /// say it (or the row does not know its device).
  String? device(AppLocalizations l10n, int? deviceNo) {
    final known = devices;
    if (known == null || deviceNo == null) return null;
    for (final device in known) {
      if (device.deviceNo != deviceNo) continue;
      if (device.prefix.trim().isNotEmpty) return device.prefix.trim();
      if (device.isHub) return l10n.syncMainDevice;
      final name = device.name.trim();
      return name.isEmpty ? l10n.syncDeviceNo(deviceNo) : name;
    }
    return deviceNo == 0 ? l10n.syncMainDevice : l10n.syncDeviceNo(deviceNo);
  }

  /// The device [deviceNo] in full ("B · Counter 2", "Counter 3 (removed)"),
  /// for a place with room for it; null as for [device].
  String? deviceInFull(AppLocalizations l10n, int? deviceNo) {
    final known = devices;
    if (known == null || deviceNo == null) return null;
    return reportDeviceLabelOf(l10n, known, deviceNo);
  }

  /// The name of whoever recorded a row, or null when rows do not say it
  /// (or nobody was signed in when it was recorded).
  String? user(String? name) {
    final text = name?.trim() ?? '';
    return users && text.isNotEmpty ? text : null;
  }

  /// The quiet line of a row — "B · Sami", "Main device · Mona · Voided by
  /// Tarek" — or null when there is nothing to say: the row is then drawn
  /// exactly as it was before this existed.
  String? line(
    AppLocalizations l10n, {
    int? deviceNo,
    String? userName,
    String? voidedBy,
  }) {
    final where = device(l10n, deviceNo);
    final who = user(userName);
    final voider = user(voidedBy);
    final parts = [
      ?where,
      ?who,
      if (voider != null) l10n.lstVoidedBy(voider),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// [WhoWhere] of the running shop. A device on its own never reads the
/// device list for it.
final whoWhereProvider = Provider<WhoWhere>((ref) {
  final users = ref.watch(multiUserProvider);
  if (!DeviceGate.isPaired) {
    return users ? const WhoWhere(users: true) : WhoWhere.nothing;
  }
  final devices = ref.watch(shopDevicesProvider).value ?? const <ShopDevice>[];
  // Only one device ever: every row is its own.
  return WhoWhere(devices: devices.length < 2 ? null : devices, users: users);
});

/// The quiet line of a row that says who and where ([WhoWhere.line]).
class WhoWhereLine extends StatelessWidget {
  const WhoWhereLine(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: color ?? theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// The line under a list's filters that says what the signed-in user's
/// scope leaves out — or null when it leaves nothing out.
String? listScopeNote(AppLocalizations l10n, ListScope scope) {
  if (scope.userId != null) return l10n.prmScopeNoteOwn;
  if (scope.thisDeviceOnly && DeviceGate.isPaired) {
    return l10n.prmScopeNoteDevice;
  }
  return null;
}

/// THE FILTER BAR OF A LIST: "All devices ▾" and "All users ▾", each shown
/// only where it means something ([offersDeviceFilter],
/// [offersUserFilter]), and under them the one line about the signed-in
/// user's scope ([listScopeNote]).
///
/// It draws NOTHING AT ALL — not a pixel — on a device on its own in a shop
/// without users.
///
/// The bar holds no state: the list that shows it keeps [value] (what was
/// chosen) and runs its queries with `listWhoProvider((area, value))`.
class ListFilterBar extends ConsumerWidget {
  const ListFilterBar({
    super.key,
    required this.area,
    required this.table,
    required this.value,
    required this.onChanged,
    this.padding = const EdgeInsets.fromLTRB(12, 0, 12, 4),
    this.note = true,
  });

  /// Whose scope narrows the list.
  final ScopeArea area;

  /// The table the list reads — a removed user is offered while rows of it
  /// are theirs.
  final String table;

  /// What is chosen.
  final ListFilter value;
  final ValueChanged<ListFilter> onChanged;
  final EdgeInsets padding;

  /// Whether the bar also says the scope's line (a screen that says it
  /// elsewhere passes false).
  final bool note;

  /// "Everything" in a menu: a popup menu cannot hand back null.
  static const int _all = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scope = ref.watch(listScopeProvider(area));
    final multiUser = ref.watch(multiUserProvider);

    final devices = offersDeviceFilter(scope)
        ? (ref.watch(shopDevicesProvider).value ?? const <ShopDevice>[])
        : const <ShopDevice>[];
    // Only the main device itself: there is nothing to choose between.
    final byDevice = devices.length >= 2;
    final byUser = offersUserFilter(scope, multiUser: multiUser);
    final offered = byUser
        ? (ref.watch(listUsersProvider(table)).value ?? const <ListUser>[])
        : const <ListUser>[];
    final scopeNote = note ? listScopeNote(l10n, scope) : null;
    if (!byDevice && !byUser && scopeNote == null) {
      return const SizedBox.shrink();
    }

    String userLabel(ListUser user) =>
        user.removed ? l10n.lstUserRemoved(user.name) : user.name;

    final chosenDevice = byDevice ? value.deviceNo : null;
    final chosenUser = byUser ? value.userId : null;
    // A bar that serves two lists (the archive's invoices and its returns)
    // can hold a user who has no rows in the one on screen — a removed user
    // with invoices and no returns. Still named, and still there to take
    // off.
    final stray = chosenUser != null &&
            offered.isNotEmpty &&
            !offered.any((user) => user.id == chosenUser)
        ? ref.watch(listUserProvider(chosenUser)).value
        : null;
    final users = [...offered, ?stray];
    String chosenUserLabel() {
      for (final user in users) {
        if (user.id == chosenUser) return userLabel(user);
      }
      // (Still being read.)
      return l10n.lstFilterUserTip;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (byDevice || byUser)
          Padding(
            key: ValueKey('list-filter-bar-${area.name}'),
            padding: padding,
            child: Row(
              children: [
                if (byDevice)
                  Flexible(
                    child: _FilterMenu(
                      menuKey: const ValueKey('list-filter-device'),
                      tooltip: l10n.lstFilterDeviceTip,
                      icon: Icons.devices_outlined,
                      label: chosenDevice == null
                          ? l10n.reportDeviceAll
                          : reportDeviceLabelOf(l10n, devices, chosenDevice),
                      active: chosenDevice != null,
                      selected: chosenDevice ?? _all,
                      items: [
                        (
                          const ValueKey('list-filter-device-all'),
                          _all,
                          l10n.reportDeviceAll,
                        ),
                        for (final device in devices)
                          (
                            ValueKey('list-filter-device-${device.deviceNo}'),
                            device.deviceNo,
                            reportDeviceLabel(l10n, device),
                          ),
                      ],
                      onSelected: (deviceNo) => onChanged(
                        value.withDevice(deviceNo == _all ? null : deviceNo),
                      ),
                    ),
                  ),
                if (byDevice && byUser) const SizedBox(width: 8),
                if (byUser)
                  Flexible(
                    child: _FilterMenu(
                      menuKey: const ValueKey('list-filter-user'),
                      tooltip: l10n.lstFilterUserTip,
                      icon: Icons.person_outline,
                      label: chosenUser == null
                          ? l10n.auditUserFilterAll
                          : chosenUserLabel(),
                      active: chosenUser != null,
                      selected: chosenUser ?? _all,
                      items: [
                        (
                          const ValueKey('list-filter-user-all'),
                          _all,
                          l10n.auditUserFilterAll,
                        ),
                        for (final user in users)
                          (
                            ValueKey('list-filter-user-${user.id}'),
                            user.id,
                            userLabel(user),
                          ),
                      ],
                      onSelected: (userId) => onChanged(
                        value.withUser(userId == _all ? null : userId),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (scopeNote != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              padding.left + 4,
              byDevice || byUser ? 2 : padding.top,
              padding.right + 4,
              6,
            ),
            child: ReportNote(
              scopeNote,
              key: const ValueKey('list-scope-note'),
              icon: Icons.visibility_outlined,
            ),
          ),
      ],
    );
  }
}

/// One choice of the bar: a pill that says what is chosen and opens the
/// list of what can be. As wide as its text, never wider than its share of
/// the row — a long name is cut, the pill stays on the screen.
class _FilterMenu extends StatelessWidget {
  const _FilterMenu({
    required this.menuKey,
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.active,
    required this.selected,
    required this.items,
    required this.onSelected,
  });

  final Key menuKey;
  final String tooltip;
  final IconData icon;
  final String label;

  /// Something other than "all" is chosen.
  final bool active;
  final int selected;
  final List<(Key, int, String)> items;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return PopupMenuButton<int>(
      key: menuKey,
      tooltip: tooltip,
      initialValue: selected,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final (key, value, text) in items)
          CheckedPopupMenuItem<int>(
            key: key,
            value: value,
            checked: value == selected,
            child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
      ],
      // A finger's height to press, whatever the pill's own.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: active ? scheme.secondaryContainer : null,
              shape: StadiumBorder(
                side: BorderSide(
                  color: active ? scheme.secondaryContainer : scheme.outline,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          theme.textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                  Icon(Icons.arrow_drop_down, size: 20, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
