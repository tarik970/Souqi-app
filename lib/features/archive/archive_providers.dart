import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/series_number.dart';
import '../../core/utils/normalize.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../core/utils/date_ranges.dart';
import '../../data/repositories/archive_repository.dart';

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
    final entries =
        await ref.read(archiveRepositoryProvider).page(filter: filter);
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
    state = AsyncData(current.copyWith(loadingMore: true));
    final next = await ref.read(archiveRepositoryProvider).page(
          filter: filter,
          after: current.entries.last.cursor,
        );
    // The filter may have changed while the page was loading, which rebuilt
    // this notifier from page one; appending now would mix two searches.
    if (!ref.mounted || ref.read(archiveFilterProvider) != filter) return;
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
/// the list, which does follow the search box.
final archiveRangeSummaryProvider =
    FutureProvider<ArchiveRangeSummary>((ref) async {
  final filter = ref.watch(archiveFilterProvider);
  return ref.watch(archiveRepositoryProvider).summary(filter);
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
