import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/activity_repository.dart';
import '../../domain/models/activity.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../activity/activity_text.dart';
import '../purchases/purchase_providers.dart' show seesCostsProvider;
import '../users/user_session.dart';

/// THE ACTIVITY LOG, READ (app 2.0.4; until then: the audit log).

final activityRepositoryProvider = Provider<ActivityRepository>(
  (ref) => ActivityRepository(ref.watch(databaseProvider).db),
);

/// The words of the log in the app's language, for whoever is signed in.
final activityTextProvider = Provider<ActivityText>(
  (ref) => ActivityText(
    l10n: lookupAppLocalizations(ref.watch(appLocaleProvider)),
    locale: ref.watch(appLocaleProvider).languageCode,
    currencies: ref.watch(currenciesProvider).value ?? const [],
    base: ref.watch(baseCurrencyProvider).value,
    seesCosts: ref.watch(seesCostsProvider),
  ),
);

/// The users the log can be narrowed to: everyone the shop has or had —
/// what a removed user did is still theirs. Empty in a shop without users
/// (no licence for them, or nobody was ever added): the filter is then not
/// there at all.
final auditUsersProvider = FutureProvider.autoDispose<List<AppUser>>((ref) {
  if (!featureOn(Feature.users)) return const <AppUser>[];
  return ref.watch(userRepositoryProvider).users(includeRemoved: true);
});

/// WHO READS THE LOG AND WHAT OF IT: the scope of the role, and the user it
/// is about for "only what they did themselves". A manager who opened it for
/// somebody else lends their own.
class ActivityReader {
  const ActivityReader({required this.scope, this.userId});

  /// The whole shop: the owner, and a shop without users.
  static const ActivityReader everything =
      ActivityReader(scope: ActivityScope.all);

  final ActivityScope scope;
  final int? userId;

  bool get isWhole => scope == ActivityScope.all;

  @override
  bool operator ==(Object other) =>
      other is ActivityReader && other.scope == scope && other.userId == userId;

  @override
  int get hashCode => Object.hash(scope, userId);
}

/// Whoever is signed in, as a reader; null = the log is not theirs to open.
final activityReaderProvider = Provider<ActivityReader?>((ref) {
  final session = ref.watch(userSessionProvider);
  final scope = session.activityScope;
  return scope == null
      ? null
      : ActivityReader(scope: scope, userId: session.currentId);
});

/// The scope of a reader in ids of this database.
final activityReachProvider = FutureProvider.autoDispose
    .family<ActivityReach, ActivityReader>(
  (ref, reader) => ref
      .watch(activityRepositoryProvider)
      .reach(reader.scope, reader: reader.userId),
);

/// Since when everything is in the log; null = only the sensitive actions so
/// far.
final activitySinceProvider = FutureProvider.autoDispose<DateTime?>(
  (ref) => ref.watch(activityRepositoryProvider).completeSince(),
);

/// The rows loaded so far and whether there may be more below them.
class AuditList {
  const AuditList({required this.entries, this.next, this.failed = false});

  final List<AuditEntry> entries;
  final ActivityCursor? next;

  /// The page under these could not be read: tapped again.
  final bool failed;

  bool get hasMore => next != null;
}

typedef ActivityQuery = ({ActivityFilter filter, ActivityReader reader});

class AuditLogNotifier extends AsyncNotifier<AuditList> {
  AuditLogNotifier(this.query);

  final ActivityQuery query;

  bool _gone = false;
  bool _loading = false;

  /// At most this many lines are read again when something new was written
  /// while the log is open.
  static const int _again = 500;

  late Map<String, String> _labels;

  @override
  Future<AuditList> build() async {
    _gone = false;
    _loading = false;
    // Another filter was chosen: the walk through the log stops.
    ref.onDispose(() => _gone = true);
    final l10n = lookupAppLocalizations(ref.watch(appLocaleProvider));
    _labels = {
      for (final action in AuditAction.values)
        action.db: auditActionLabel(l10n, action.db),
    };
    final shown = state.value?.entries.length ?? 0;
    final repository = ref.watch(activityRepositoryProvider);
    final reach = await ref.watch(activityReachProvider(query.reader).future);
    final page = await repository.page(
      query.filter,
      reach: reach,
      limit: min(_again, max(ActivityRepository.pageSize, shown)),
      labels: _labels,
      cancelled: () => _gone,
    );
    return AuditList(entries: page.entries, next: page.next);
  }

  /// Appends the next page under the last row shown.
  Future<void> loadMore() async {
    final current = state.value;
    final after = current?.next;
    if (current == null || after == null || _loading) return;
    _loading = true;
    AuditList next;
    try {
      final page = await ref.read(activityRepositoryProvider).page(
            query.filter,
            reach: await ref.read(activityReachProvider(query.reader).future),
            after: after,
            labels: _labels,
            cancelled: () => _gone,
          );
      next = AuditList(
        entries: [...current.entries, ...page.entries],
        next: page.next,
      );
    } on Object {
      next = AuditList(entries: current.entries, next: after, failed: true);
    }
    _loading = false;
    // (Read again meanwhile: that list is the newer one.)
    if (!ref.mounted || !identical(state.value, current)) return;
    state = AsyncData(next);
  }
}

final auditLogProvider = AsyncNotifierProvider.autoDispose
    .family<AuditLogNotifier, AuditList, ActivityQuery>(AuditLogNotifier.new);
