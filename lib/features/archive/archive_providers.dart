import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/series_number.dart';
import '../../core/utils/normalize.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../data/repositories/archive_repository.dart';
import '../../data/repositories/list_filter.dart';
import '../../domain/models/permission.dart';
import '../reports/list_filter_bar.dart';
import '../users/user_session.dart';

/// The archive's current filters. Changing any of them rebuilds
/// [archiveListProvider] from the first page.
class ArchiveFilterNotifier extends Notifier<ArchiveFilter> {
  @override
  ArchiveFilter build() => const ArchiveFilter();

  /// Applies a date preset, resolving it to real dates. [ArchivePeriod.all]
  /// clears the bounds; [ArchivePeriod.custom] is set by [setCustomRange].
  void setPeriod(ArchivePeriod period, {DateTime? now}) {
    final range = resolvePeriod(period, now: now);
    state = state.copyWith(
      preset: period,
      from: () => range?.from,
      to: () => range?.to,
    );
  }

  /// "Today", "Yesterday", "This week" and "This month" are resolved to
  /// dates when they are chosen — and a shop phone is never switched off:
  /// the next morning "Today" would still be yesterday's dates, and "Delete
  /// these invoices" would delete yesterday. Called when the archive opens
  /// and when the app comes back to the front: the dates follow the day.
  void refreshRelativePeriod({DateTime? now}) {
    final range = resolvePeriod(state.preset, now: now);
    if (range == null) return; // "All" or a custom range: nothing relative.
    if (range.from == state.from && range.to == state.to) return;
    setPeriod(state.preset, now: now);
  }

  void setCustomRange(DateTime first, DateTime last) {
    final range = customRange(first, last);
    state = state.copyWith(
      preset: ArchivePeriod.custom,
      from: () => range.from,
      to: () => range.to,
    );
  }

  /// The invoice-number box: a number as it is shown — "17", or with its
  /// device's prefix "B-17" / "b17" (app 1.4.1). Anything else is no
  /// filter at all.
  void setInvoiceNo(String text) {
    final typed = TypedDocumentNumber.parse(normalizeDigits(text));
    state = state.copyWith(
      invoiceNo: () => typed?.seriesNo,
      invoicePrefix: () => typed?.prefix,
    );
  }

  /// All invoices, only the voided ones, or the return documents.
  void setStatus(ArchiveStatus status) =>
      state = state.copyWith(status: status);

  void setProductQuery(String query) =>
      state = state.copyWith(productQuery: query);

  void setCustomerQuery(String query) =>
      state = state.copyWith(customerQuery: query);

  void clear() => state = const ArchiveFilter();
}

final archiveFilterProvider =
    NotifierProvider<ArchiveFilterNotifier, ArchiveFilter>(
  ArchiveFilterNotifier.new,
);

/// WHOSE INVOICES THE ARCHIVE LISTS (app 1.4.5): the device and the user
/// chosen in its bar (`ListFilterBar`). Kept like the archive's other
/// filters — it is still chosen when the archive is opened again — and back
/// to "everybody" when another user signs in: the choice was the other
/// one's.
class ArchiveWhoChoice extends Notifier<ListFilter> {
  @override
  ListFilter build() {
    ref.watch(userSessionProvider.select((s) => s.currentId));
    return ListFilter.none;
  }

  void choose(ListFilter who) => state = who;
}

final archiveWhoChoiceProvider =
    NotifierProvider<ArchiveWhoChoice, ListFilter>(ArchiveWhoChoice.new);

/// What the archive's lists run with: the choice of its bar inside the
/// scope of whoever is signed in — `ScopeArea.invoices` for the invoices
/// and the voided ones, `ScopeArea.returns` for the return documents
/// (`listWho`). Nothing at all in a shop with one device and no users.
///
/// AN INVOICE NUMBER TYPED IN THE SEARCH (app 1.4.6) finds every user's
/// invoice for whoever may correct other users' sales
/// (`Permission.correctOthers`): the list stays their own, the one sale a
/// customer brings back is found by its number.
final archiveWhoProvider = Provider.family<ListFilter, ScopeArea>((ref, area) {
  final who =
      ref.watch(listWhoProvider((area, ref.watch(archiveWhoChoiceProvider))));
  if (who.isNone || area != ScopeArea.invoices) return who;
  if (!ref.watch(othersByNumberProvider)) return who;
  return ref.watch(
    archiveFilterProvider.select((filter) => filter.invoiceNo != null),
  )
      ? ListFilter.none
      : who;
});

/// The signed-in user's invoice list leaves other users' (or devices')
/// sales out, and they may correct them: found by the invoice number.
final othersByNumberProvider = Provider<bool>(
  (ref) =>
      !ref.watch(listScopeProvider(ScopeArea.invoices)).isAll &&
      ref.watch(allowsProvider(Permission.correctOthers)),
);

/// The rows loaded so far, and whether there are more below them.
class ArchiveList {
  const ArchiveList({
    required this.entries,
    required this.hasMore,
    this.loadingMore = false,
  });

  final List<ArchiveEntry> entries;

  /// The last page came back full, so there is probably another one.
  final bool hasMore;

  /// A page is being fetched right now (the spinner at the end of the list).
  final bool loadingMore;

  ArchiveList copyWith({
    List<ArchiveEntry>? entries,
    bool? hasMore,
    bool? loadingMore,
  }) =>
      ArchiveList(
        entries: entries ?? this.entries,
        hasMore: hasMore ?? this.hasMore,
        loadingMore: loadingMore ?? this.loadingMore,
      );
}

/// The archive list, loaded a page at a time.
///
/// Only what has been scrolled to is in memory, and each page is fetched by
/// the key of the last row rather than an OFFSET, so an archive of 50,000
/// invoices costs the same per page as one of 50.
class ArchiveListNotifier extends AsyncNotifier<ArchiveList> {
  @override
  Future<ArchiveList> build() async {
    // Watched, not read: editing a filter starts the list again from the top.
    final filter = ref.watch(archiveFilterProvider);
    // Whose invoices, and whether the rows say who recorded them (a shop
    // with users): another choice, another user, starts again too.
    final who = ref.watch(archiveWhoProvider(ScopeArea.invoices));
    final names = ref.watch(multiUserProvider);
    final entries = await ref
        .read(archiveRepositoryProvider)
        .page(filter: filter, who: who, names: names);
    return ArchiveList(
      entries: entries,
      hasMore: entries.length == ArchiveRepository.pageSize,
    );
  }

  /// Appends the next page. Safe to call on every scroll event: it does
  /// nothing while a page is already in flight or the end has been reached.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        !current.hasMore ||
        current.loadingMore ||
        current.entries.isEmpty) {
      return;
    }
    final filter = ref.read(archiveFilterProvider);
    final who = ref.read(archiveWhoProvider(ScopeArea.invoices));
    state = AsyncData(current.copyWith(loadingMore: true));
    final next = await ref.read(archiveRepositoryProvider).page(
          filter: filter,
          after: current.entries.last.cursor,
          who: who,
          names: ref.read(multiUserProvider),
        );
    // The filter may have changed while the page was loading, which rebuilt
    // this notifier from page one; appending now would mix two searches.
    if (!ref.mounted ||
        ref.read(archiveFilterProvider) != filter ||
        ref.read(archiveWhoProvider(ScopeArea.invoices)) != who) {
      return;
    }
    state = AsyncData(ArchiveList(
      entries: [...current.entries, ...next],
      hasMore: next.length == ArchiveRepository.pageSize,
    ));
  }
}

final archiveListProvider =
    AsyncNotifierProvider<ArchiveListNotifier, ArchiveList>(
  ArchiveListNotifier.new,
);

/// Count and total of everything the current filter matches — the line above
/// the list, which does follow the search box, and (app 1.4.5) the device,
/// the user and the scope the list is narrowed to.
final archiveRangeSummaryProvider =
    FutureProvider<ArchiveRangeSummary>((ref) async {
  final filter = ref.watch(archiveFilterProvider);
  return ref.watch(archiveRepositoryProvider).summary(
        filter,
        who: ref.watch(archiveWhoProvider(ScopeArea.invoices)),
      );
});

/// Count and total for ONE explicit set of criteria.
///
/// The delete confirmation asks for exactly the criteria the delete will be
/// given ([ArchiveFilter.datesOnly]), so the figure it shows and the rows
/// that go cannot drift apart — not even if a screen forgot to gate the
/// action.
final deleteSummaryProvider =
    FutureProvider.family<ArchiveRangeSummary, ArchiveFilter>(
  (ref, filter) => ref.watch(archiveRepositoryProvider).summary(filter),
);

/// How many of the invoices a delete is about to remove carry a debt — what
/// the confirmation says before they go ("the debts stay in the customers'
/// accounts"). Counted for the same criteria as [deleteSummaryProvider];
/// zero while the debt ledger is off.
final deleteDebtCountProvider = FutureProvider.family<int, ArchiveFilter>(
  (ref, filter) => featureOn(Feature.debt)
      ? ref.watch(archiveRepositoryProvider).countCarryingDebt(filter)
      : Future.value(0),
);

/// One invoice with its items, for the detail screen.
final archivedInvoiceProvider =
    FutureProvider.family((ref, int id) =>
        ref.watch(archiveRepositoryProvider).getById(id));

/// Who recorded invoice [id] and who voided it, by name — what its own page
/// says in a shop with users (app 1.4.5). Nothing is read in a shop
/// without them. Read again with the invoice (a void names its voider).
final invoiceAuthorsProvider = FutureProvider.autoDispose
    .family<({String? recordedBy, String? voidedBy}), int>((ref, id) {
  if (!ref.watch(multiUserProvider)) {
    return (recordedBy: null, voidedBy: null);
  }
  ref.watch(archivedInvoiceProvider(id));
  return ref.watch(archiveRepositoryProvider).authorsOf(id);
});
