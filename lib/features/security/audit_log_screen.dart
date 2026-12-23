import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/region_format.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/archive_repository.dart';
import '../../domain/models/activity.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../activity/activity_alerts_screen.dart' show ActivityAlertsScreen;
import '../activity/activity_details_screen.dart';
import '../activity/activity_export.dart';
import '../activity/activity_filter_screen.dart';
import '../activity/activity_text.dart';
import '../reports/list_filter_bar.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'audit_providers.dart';
import 'pin_dialogs.dart';
import 'pin_session.dart';

export '../activity/activity_text.dart' show auditActionLabel;

/// OPENS THE ACTIVITY LOG for whoever may read it: behind the PIN in a shop
/// without users, by "View activity log" in a shop with them — or once, by a
/// manager's PIN, who then lends what THEY may see of it.
Future<void> openActivityLog(
  BuildContext context, {
  ActivityFilter filter = ActivityFilter.none,
}) async {
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final session = container.read(userSessionProvider);
  ActivityReader? reader;
  if (session.multiUser) {
    final approval = await authorizeBy(context, Permission.viewActivityLog);
    if (approval == null) return;
    reader = container.read(activityReaderProvider);
    if (approval.approvedByUserId case final int lender) {
      for (final user in session.users) {
        if (user.id != lender) continue;
        final scope = session.roleOf(user)?.activityScope;
        reader = scope == null
            ? null
            : ActivityReader(scope: scope, userId: lender);
      }
    }
  } else {
    if (!await requirePin(context)) return;
    reader = ActivityReader.everything;
  }
  if (reader == null || !navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => AuditLogScreen(filter: filter, reader: reader),
    ),
  );
}

/// THE ACTIVITY LOG (app 2.0.4): who did what, when, on which device — newest
/// first, searched and filtered; a tap shows everything about a line and
/// opens its document. Read only: nobody changes or deletes a line, and there
/// is nothing here that would.
///
/// Opened by [openActivityLog], which asks for the PIN or the permission.
class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({
    super.key,
    this.filter = ActivityFilter.none,
    this.reader,
  });

  /// What is shown first (an alert opens its own lines).
  final ActivityFilter filter;

  /// Null = whoever is signed in.
  final ActivityReader? reader;

  static const List<ArchivePeriod> periods = [
    ArchivePeriod.all,
    ArchivePeriod.today,
    ArchivePeriod.yesterday,
    ArchivePeriod.thisWeek,
    ArchivePeriod.thisMonth,
    ArchivePeriod.custom,
  ];

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  late ActivityFilter _filter = widget.filter;
  late ArchivePeriod _period =
      widget.filter.from == null && widget.filter.to == null
          ? ArchivePeriod.all
          : ArchivePeriod.custom;
  late final _search = TextEditingController(text: widget.filter.text);
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  static String _periodLabel(AppLocalizations l10n, ArchivePeriod period) =>
      switch (period) {
        ArchivePeriod.all => l10n.periodAll,
        ArchivePeriod.today => l10n.periodToday,
        ArchivePeriod.yesterday => l10n.periodYesterday,
        ArchivePeriod.thisWeek => l10n.periodThisWeek,
        ArchivePeriod.thisMonth => l10n.periodThisMonth,
        ArchivePeriod.custom => l10n.periodCustom,
      };

  void _dates(ArchivePeriod period, DateRange? range) => setState(() {
        _period = period;
        _filter =
            _filter.copyWith(from: () => range?.from, to: () => range?.to);
      });

  Future<void> _select(ArchivePeriod value) async {
    if (value != ArchivePeriod.custom) {
      return _dates(value, resolvePeriod(value));
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 1, now.month, now.day),
    );
    if (picked == null || !mounted) return;
    _dates(value, customRange(picked.start, picked.end));
  }

  /// A search starts when the typing pauses.
  void _typed(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () => _find(text));
    // (The cross that empties the box.)
    setState(() {});
  }

  void _find(String text) {
    _typing?.cancel();
    if (!mounted) return;
    setState(() => _filter = _filter.copyWith(text: text.trim()));
  }

  Future<void> _choose(ActivityReader reader) async {
    final chosen = await Navigator.of(context).push(
      MaterialPageRoute<ActivityFilter>(
        builder: (_) => ActivityFilterScreen(filter: _filter, reader: reader),
      ),
    );
    if (chosen != null && mounted) setState(() => _filter = chosen);
  }

  void _clear() {
    _typing?.cancel();
    _search.clear();
    setState(() {
      _filter = ActivityFilter.none;
      _period = ArchivePeriod.all;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final reader = widget.reader ?? ref.watch(activityReaderProvider);
    if (reader == null) {
      // The permission was taken away while the log was open.
      return Scaffold(
        appBar: AppBar(title: Text(l10n.auditLogTitle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              l10n.actNotAllowed,
              key: const ValueKey('activity-refused'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    final query = (filter: _filter, reader: reader);
    final log = ref.watch(auditLogProvider(query));
    final data = log.value;

    return PinGuardedRoute(
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.auditLogTitle),
          actions: [
            // The alerts and "Notify me on this phone" (app 2.0.5) — on a
            // counter too, for whoever reads the log there by themselves.
            if (widget.filter.isNone &&
                ref.watch(activityReaderProvider) == reader)
              IconButton(
                key: const ValueKey('activity-alerts'),
                tooltip: l10n.actAlertsTitle,
                icon: const Icon(Icons.notifications_active_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ActivityAlertsScreen(),
                  ),
                ),
              ),
            Badge(
              isLabelVisible: _filter.chosen > 0,
              label: Text('${_filter.chosen}'),
              offset: const Offset(-6, 6),
              child: IconButton(
                key: const ValueKey('activity-filter'),
                tooltip: l10n.actFilter,
                icon: const Icon(Icons.filter_list),
                onPressed: () => _choose(reader),
              ),
            ),
            ActivityExportButton(query: query),
          ],
        ),
        body: CustomScrollView(
          key: const ValueKey('audit-list'),
          slivers: [
            SliverToBoxAdapter(child: _head(l10n, reader)),
            if (log.isLoading && data == null)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(key: ValueKey('audit-loading')),
              )
            else if (log.hasError && data == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: LoadErrorView(
                  log.error!,
                  log.stackTrace ?? StackTrace.empty,
                ),
              )
            else if (data != null && data.entries.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _filter.chosen == 0 && _filter.text.isEmpty
                          ? l10n.auditEmpty
                          : l10n.actEmptyFiltered,
                      key: const ValueKey('audit-empty'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else if (data != null)
              SliverList.separated(
                itemCount: data.entries.length + 1,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (index < data.entries.length) {
                    return ActivityTile(entry: data.entries[index]);
                  }
                  return data.hasMore
                      ? _MoreRow(
                          key: ValueKey('audit-more-${data.entries.length}'),
                          failed: data.failed,
                          load: () => ref
                              .read(auditLogProvider(query).notifier)
                              .loadMore(),
                        )
                      : const _LogEnd();
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _head(AppLocalizations l10n, ActivityReader reader) {
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final dates = shortDateFormat(locale);
    final range = (_filter.from, _filter.to);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            key: const ValueKey('activity-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: _typed,
            onSubmitted: _find,
            decoration: InputDecoration(
              isDense: true,
              hintText: l10n.actSearchHint,
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey('activity-search-clear'),
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _search.clear();
                        _find('');
                      },
                    ),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Row(
            children: [
              for (final value in AuditLogScreen.periods) ...[
                if (value != AuditLogScreen.periods.first)
                  const SizedBox(width: 8),
                ChoiceChip(
                  key: ValueKey('audit-period-${value.name}'),
                  label: Text(_periodLabel(l10n, value)),
                  selected: _period == value,
                  onSelected: (_) => _select(value),
                ),
              ],
            ],
          ),
        ),
        // Whose lines (app 1.3.0) — only in a shop that has users, and only
        // for a reader who sees more than one of them.
        if (reader.scope != ActivityScope.own && reader.scope.userUuid == null)
          _UserChips(
            selected: _filter.userId,
            onSelected: (id) =>
                setState(() => _filter = _filter.copyWith(userId: () => id)),
          ),
        if (range case (final from?, final to?))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.periodRangeLabel(
                dates.format(from),
                dates.format(to.subtract(const Duration(days: 1))),
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (_filter.chosen > (_filter.userId == null ? 0 : 1))
          ActivityFilterChips(
            filter: _filter,
            onChanged: (filter) => setState(() => _filter = filter),
          ),
        if (!_filter.isNone)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('activity-clear'),
              onPressed: _clear,
              icon: const Icon(Icons.filter_list_off, size: 18),
              label: Text(l10n.actFilterClear),
            ),
          ),
        if (!reader.isWhole)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              l10n.actScopeNote,
              key: const ValueKey('activity-scope-note'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// The last row while there is more: it asks for the next page the moment it
/// comes into sight.
class _MoreRow extends StatefulWidget {
  const _MoreRow({super.key, required this.failed, required this.load});

  final bool failed;
  final VoidCallback load;

  @override
  State<_MoreRow> createState() => _MoreRowState();
}

class _MoreRowState extends State<_MoreRow> {
  @override
  void initState() {
    super.initState();
    if (widget.failed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.load();
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(12),
        child: OutlinedButton(
          key: const ValueKey('audit-load-more'),
          onPressed: widget.load,
          child: Text(AppLocalizations.of(context).loadMore),
        ),
      );
}

/// Under the oldest line: since when everything is recorded.
class _LogEnd extends ConsumerWidget {
  const _LogEnd();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final since = ref.watch(activitySinceProvider).value;
    if (since == null) return const SizedBox.shrink();
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        AppLocalizations.of(context)
            .actSince(shortDateFormat(locale).format(since.toLocal())),
        key: const ValueKey('activity-since'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}

/// "All users" and one chip per user the shop has or had. Not there at all
/// in a shop without users.
class _UserChips extends ConsumerWidget {
  const _UserChips({required this.selected, required this.onSelected});

  final int? selected;
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(auditUsersProvider).value ?? const [];
    if (users.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      key: const ValueKey('audit-user-filter'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          ChoiceChip(
            key: const ValueKey('audit-user-all'),
            label: Text(l10n.auditUserFilterAll),
            selected: selected == null,
            onSelected: (_) => onSelected(null),
          ),
          for (final user in users) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              key: ValueKey('audit-user-${user.id}'),
              label: Text(user.name),
              selected: selected == user.id,
              onSelected: (_) => onSelected(user.id),
            ),
          ],
        ],
      ),
    );
  }
}

/// One line: what was done, its facts, when, by whom, on which device.
class ActivityTile extends ConsumerWidget {
  const ActivityTile({super.key, required this.entry});

  final AuditEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = ref.watch(activityTextProvider);
    final facts = text.facts(entry);
    final device = ref.watch(whoWhereProvider).device(l10n, entry.deviceNo);
    return ListTile(
      key: ValueKey('audit-${entry.id}'),
      leading: Icon(auditActionIcon(entry.action)),
      title: Text(text.title(entry)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (facts.isNotEmpty)
            Text(
              facts.join(' · '),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          // WHO (app 1.3.0): the user who was signed in, in a shop that has
          // users; a line from before it had them says only when. WHERE (app
          // 2.0.4): the device, in a shop that has several.
          Text(
            [
              text.when(entry),
              if (entry.userName case final name?) l10n.auditUserBy(name),
              ?device,
            ].join(' · '),
            key: ValueKey('audit-${entry.id}-when'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ActivityDetailsScreen(entry: entry),
        ),
      ),
    );
  }
}
