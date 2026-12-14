import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/normalize.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/backup/year_archive_service.dart';
import '../../data/repositories/archive_repository.dart';
import '../../data/repositories/invoice_correction_repository.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/invoice_return.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_output.dart';
import '../debts/debt_widgets.dart';
import '../invoice/invoice_actions.dart';
import '../invoice/invoice_preview.dart';
import '../invoice/invoice_providers.dart';
import '../returns/return_paper.dart';
import 'year_archive_dialogs.dart';

/// What the viewer reads an opened archive file with: the app's own
/// repositories, on the archive's database instead of the shop's.
///
/// READ-ONLY BY CONSTRUCTION: only the reading calls are reachable from
/// here, and every invoice or return that leaves it is marked
/// [Invoice.fromArchive] — it has no row id, so nothing of the shop's own
/// database (card codes, the ledger) can ever be taken for its.
class ArchiveReader {
  ArchiveReader(this.opened)
      : _archive = ArchiveRepository(opened.database.db),
        _returns = InvoiceCorrectionRepository(opened.database.db);

  final OpenedArchiveFile opened;
  final ArchiveRepository _archive;
  final InvoiceCorrectionRepository _returns;

  /// Rows a search shows at most, per kind of match.
  static const int searchLimit = 200;

  /// One page of the invoices, newest first.
  Future<List<ArchiveEntry>> page({
    DateTime? from,
    DateTime? to,
    ArchiveCursor? after,
  }) =>
      _archive.page(
        filter: ArchiveFilter(from: from, to: to),
        after: after,
      );

  /// The invoices [query] finds: by number when it is one, and by customer
  /// (name, phone, account number) or product name — newest first.
  Future<List<ArchiveEntry>> search(
    String query, {
    DateTime? from,
    DateTime? to,
  }) async {
    final text = query.trim();
    // "17", or with its device's prefix "B-17" (app 1.4.1).
    final number = TypedDocumentNumber.parse(normalizeDigits(text));
    final filters = [
      if (number != null)
        ArchiveFilter(
          from: from,
          to: to,
          invoiceNo: number.seriesNo,
          invoicePrefix: number.prefix,
        ),
      ArchiveFilter(from: from, to: to, customerQuery: text),
      ArchiveFilter(from: from, to: to, productQuery: text),
    ];
    final found = <int, ArchiveEntry>{};
    for (final filter in filters) {
      for (final entry
          in await _archive.page(filter: filter, limit: searchLimit)) {
        found[entry.id] = entry;
      }
    }
    return found.values.toList()
      ..sort((a, b) {
        final byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
  }

  /// The return documents, newest first — narrowed like [search].
  Future<List<InvoiceReturn>> returns(
    String query, {
    DateTime? from,
    DateTime? to,
  }) async {
    final text = query.trim();
    final number = TypedDocumentNumber.parse(normalizeDigits(text));
    final filters = text.isEmpty
        ? [ArchiveFilter(from: from, to: to)]
        : [
            if (number != null)
              ArchiveFilter(
                from: from,
                to: to,
                invoiceNo: number.seriesNo,
                invoicePrefix: number.prefix,
              ),
            ArchiveFilter(from: from, to: to, customerQuery: text),
            ArchiveFilter(from: from, to: to, productQuery: text),
          ];
    final found = <int, InvoiceReturn>{};
    for (final filter in filters) {
      for (final document
          in await _returns.returnsPage(filter, limit: searchLimit)) {
        found[document.id] = document;
      }
    }
    return found.values.toList()
      ..sort((a, b) {
        final byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
  }

  /// The invoice with the archive's row [id], marked as out of an archive,
  /// and the returns made from it.
  Future<({Invoice invoice, List<InvoiceReturn> returns})?> invoice(
    int id,
  ) async {
    final invoice = await _archive.getById(id);
    if (invoice == null) return null;
    return (
      invoice: invoice.copyWith(fromArchive: true),
      returns: [
        for (final document in await _returns.returnsOf(id))
          document.asArchived(),
      ],
    );
  }

  /// The whole return document (with its lines) of the archive's row [id].
  Future<InvoiceReturn?> returnDocument(int id) async =>
      (await _returns.returnById(id))?.asArchived();
}

String _amount(
  int minor,
  String code,
  List<Currency> currencies,
  String locale,
) {
  final currency = currencies.where((c) => c.code == code).firstOrNull;
  return formatMinor(
    minor,
    decimals: currency?.decimalPlaces ?? 0,
    locale: locale,
    symbol: currency == null || currency.symbol.isEmpty ? code : currency.symbol,
  );
}

/// AN ARCHIVE FILE, OPEN — read-only: what the file says about itself, its
/// invoices and its returns with one search box and a date filter, and each
/// of them as the paper it was, to print or share again marked "ARCHIVE"
/// and "COPY". Nothing here voids, returns, edits or deletes.
///
/// The archive is the caller's ([opened]): it is closed, and its decrypted
/// copy deleted, by whoever pushed this page.
class ArchiveViewerScreen extends ConsumerStatefulWidget {
  const ArchiveViewerScreen({super.key, required this.opened});

  final OpenedArchiveFile opened;

  @override
  ConsumerState<ArchiveViewerScreen> createState() =>
      _ArchiveViewerScreenState();
}

class _ArchiveViewerScreenState extends ConsumerState<ArchiveViewerScreen> {
  late final ArchiveReader _reader = ArchiveReader(widget.opened);
  final _search = TextEditingController();
  final _scroll = ScrollController();

  /// The search box hangs on a key: turning the phone MOVES it (from above
  /// the list to the list's first row, see `build`) — what was typed and
  /// the keyboard stay.
  final _searchBox = GlobalKey(debugLabel: 'archive viewer: the search box');
  Timer? _debounce;

  bool _showReturns = false;
  DateTimeRange? _dates;

  /// Counts the loads: an answer that comes back for an older question is
  /// dropped.
  int _generation = 0;
  bool _loading = true;
  bool _hasMore = false;
  Object? _error;
  List<ArchiveEntry> _invoices = const [];
  List<InvoiceReturn> _returns = const [];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  DateTime? get _from => _dates?.start;

  DateTime? get _to {
    final end = _dates?.end;
    return end == null ? null : DateTime(end.year, end.month, end.day + 1);
  }

  void _onScroll() {
    if (_hasMore &&
        !_loading &&
        _scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _search.text.trim();
      var invoices = const <ArchiveEntry>[];
      var returns = const <InvoiceReturn>[];
      var more = false;
      if (_showReturns) {
        returns = await _reader.returns(query, from: _from, to: _to);
      } else if (query.isEmpty) {
        invoices = await _reader.page(from: _from, to: _to);
        more = invoices.length >= ArchiveRepository.pageSize;
      } else {
        invoices = await _reader.search(query, from: _from, to: _to);
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _invoices = invoices;
        _returns = returns;
        _hasMore = more;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_invoices.isEmpty) return;
    final generation = _generation;
    setState(() => _loading = true);
    try {
      final next = await _reader.page(
        from: _from,
        to: _to,
        after: _invoices.last.cursor,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _invoices = [..._invoices, ...next];
        _hasMore = next.length >= ArchiveRepository.pageSize;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _hasMore = false;
        _loading = false;
      });
    }
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load();
    });
  }

  Future<void> _pickDates() async {
    final manifest = widget.opened.manifest;
    final first = manifest.rangeFrom.toLocal();
    // Returns of the period's invoices can be dated after it.
    final last = DateTime(2100);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: last,
      initialDateRange: _dates,
    );
    if (picked == null || !mounted) return;
    setState(() => _dates = picked);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final currencies =
        ref.watch(currenciesProvider).value ?? const <Currency>[];
    final manifest = widget.opened.manifest;
    final dates = _dates;
    final empty = _showReturns ? _returns.isEmpty : _invoices.isEmpty;
    final rows = _showReturns ? _returns.length : _invoices.length;
    final compact = _search.text.trim().isNotEmpty ||
        MediaQuery.viewInsetsOf(context).bottom > 0;
    final sideways = isSidewaysPhone(context);

    // The rows above the list — fixed upright, the list's first rows on a
    // phone held sideways (see the body).
    final fixedRows = <Widget>[
      KeyedSubtree(
        key: _searchBox,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            key: const ValueKey('archive-viewer-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _load(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.archiveFileSearchHint,
              suffixIcon: IconButton(
                key: const ValueKey('archive-viewer-dates'),
                tooltip: l10n.archiveFileFilterDates,
                icon: const Icon(Icons.date_range_outlined),
                onPressed: _pickDates,
              ),
            ),
          ),
        ),
      ),
      if (dates != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: InputChip(
              key: const ValueKey('archive-viewer-dates-chip'),
              label: Text(
                '${shortDateFormat(locale).format(dates.start)} – '
                '${shortDateFormat(locale).format(dates.end)}',
              ),
              deleteButtonTooltipMessage: l10n.archiveFileClearDates,
              onDeleted: () {
                setState(() => _dates = null);
                _load();
              },
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: SegmentedButton<bool>(
          key: const ValueKey('archive-viewer-kind'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: false,
              label: Text(l10n.docKindInvoice),
            ),
            ButtonSegment(
              value: true,
              label: Text(l10n.docKindReturn),
            ),
          ],
          selected: {_showReturns},
          onSelectionChanged: (selection) {
            setState(() => _showReturns = selection.single);
            _load();
          },
        ),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.archiveFileViewerTitle(localizeDigits(manifest.label, locale)),
        ),
      ),
      // The search and the two kinds stay where they are; the list below
      // them scrolls. The file's own facts make room for the results while
      // something is typed or the keyboard is up.
      //
      // A PHONE HELD SIDEWAYS (app 1.4.5): the search and the two kinds are
      // the FIRST ROWS OF THE LIST and scroll with it. Fixed above it they
      // took 136 dp of a page that has 280 — and with the keyboard up, when
      // it has 80, the page overflowed over the box being typed in.
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!sideways) ...fixedRows,
          Expanded(
            child: CustomScrollView(
              key: const ValueKey('archive-viewer'),
              controller: _scroll,
              slivers: [
                if (sideways)
                  for (final row in fixedRows) SliverToBoxAdapter(child: row),
                if (!compact)
                  SliverToBoxAdapter(
                    child: Card(
                      key: const ValueKey('archive-viewer-info'),
                      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.lock_outline,
                                  size: 18,
                                  color: theme.colorScheme.outline,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    l10n.archiveFileReadOnly,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (final fact in archiveFileFacts(
                              l10n,
                              manifest,
                              locale: locale,
                            ))
                              Text(fact),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_error != null)
                  SliverToBoxAdapter(child: LoadErrorView(_error!))
                else if (empty && _loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  )
                else if (empty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        _showReturns
                            ? l10n.archiveNoReturns
                            : l10n.archiveNoMatches,
                        key: const ValueKey('archive-viewer-empty'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  SliverList.separated(
                    itemCount: rows,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) => _showReturns
                        ? ArchivedReturnTile(
                            document: _returns[index],
                            reader: _reader,
                            currencies: currencies,
                          )
                        : _ArchivedInvoiceTile(
                            entry: _invoices[index],
                            reader: _reader,
                            currencies: currencies,
                          ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArchivedInvoiceTile extends ConsumerWidget {
  const _ArchivedInvoiceTile({
    required this.entry,
    required this.reader,
    required this.currencies,
  });

  final ArchiveEntry entry;
  final ArchiveReader reader;
  final List<Currency> currencies;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final customer = entry.customerName?.trim() ?? '';
    final details = [
      shortDateFormat(locale).add_jm().format(entry.createdAt.toLocal()),
      l10n.archiveItemsLabel(
        formatMinor(entry.itemCount, decimals: 0, locale: locale),
      ),
      if (customer.isNotEmpty) customer,
    ].join(' · ');

    return InkWell(
      key: ValueKey('archived-invoice-${entry.invoiceNo}'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ArchivedInvoiceScreen(reader: reader, invoiceId: entry.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.invoiceNoLabel(
                      documentNumber(
                        formatMinor(
                          entry.seriesNo,
                          decimals: 0,
                          locale: locale,
                        ),
                        entry.seriesPrefix,
                      ),
                    ),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      _amount(
                        entry.totalMinor,
                        entry.currencyCode,
                        currencies,
                        locale,
                      ),
                      maxLines: 1,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        // A voided total is money that was not made.
                        color: entry.isVoided
                            ? theme.colorScheme.outline
                            : theme.colorScheme.primary,
                        decoration:
                            entry.isVoided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Text(
              details,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            if (entry.isVoided || entry.returnCount > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (entry.isVoided) DebtBadge(l10n.invoiceVoidMark),
                    if (entry.returnCount > 0)
                      DebtBadge(l10n.archiveHasReturns, alert: false),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One return document of an archive file in a list. A tap opens it.
class ArchivedReturnTile extends ConsumerWidget {
  const ArchivedReturnTile({
    super.key,
    required this.document,
    required this.reader,
    required this.currencies,
    this.showInvoice = true,
  });

  final InvoiceReturn document;
  final ArchiveReader reader;
  final List<Currency> currencies;
  final bool showInvoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value, String? prefix) => documentNumber(
          formatMinor(value, decimals: 0, locale: locale),
          prefix,
        );
    final customer = document.customerName?.trim() ?? '';
    final facts = [
      if (showInvoice)
        l10n.returnFromInvoice(
          number(document.invoiceSeriesNo, document.invoiceSeriesPrefix),
        ),
      shortDateFormat(locale).add_jm().format(document.createdAt.toLocal()),
      refundMethodLabel(l10n, document.method),
      if (showInvoice && customer.isNotEmpty) customer,
    ].join(' · ');

    return InkWell(
      key: ValueKey('archived-return-${document.returnNo}'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ArchivedReturnScreen(reader: reader, returnId: document.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.returnNoLabel(
                      number(document.seriesNo, document.seriesPrefix),
                    ),
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    facts,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  _amount(
                    document.refundMinor,
                    document.currencyCode,
                    currencies,
                    locale,
                  ),
                  maxLines: 1,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Anything printed or shared from here is marked ARCHIVE and COPY."
class _ArchiveCopyNotice extends StatelessWidget {
  const _ArchiveCopyNotice();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Row(
      key: const ValueKey('archived-copy-notice'),
      children: [
        Icon(
          Icons.inventory_2_outlined,
          size: 18,
          color: theme.colorScheme.outline,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            l10n.archiveFileCopyNotice,
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// ONE INVOICE OF AN ARCHIVE FILE: the paper itself, and the same Print /
/// Share / WhatsApp / Save bar as any invoice — everything it puts out is
/// marked "ARCHIVE" and "COPY". No return, no void, no delete: the invoice
/// is not in the shop's database any more.
class ArchivedInvoiceScreen extends ConsumerStatefulWidget {
  const ArchivedInvoiceScreen({
    super.key,
    required this.reader,
    required this.invoiceId,
  });

  final ArchiveReader reader;
  final int invoiceId;

  @override
  ConsumerState<ArchivedInvoiceScreen> createState() =>
      _ArchivedInvoiceScreenState();
}

class _ArchivedInvoiceScreenState
    extends ConsumerState<ArchivedInvoiceScreen> {
  late final Future<({Invoice invoice, List<InvoiceReturn> returns})?> _data =
      widget.reader.invoice(widget.invoiceId);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final label = widget.reader.opened.manifest.label;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.archiveFileViewerTitle(localizeDigits(label, locale)),
        ),
      ),
      body: FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadErrorView(snapshot.error!, snapshot.stackTrace);
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.invoiceNotFound, textAlign: TextAlign.center),
              ),
            );
          }
          return _ArchivedInvoiceBody(
            invoice: data.invoice,
            returns: data.returns,
            reader: widget.reader,
          );
        },
      ),
    );
  }
}

class _ArchivedInvoiceBody extends ConsumerWidget {
  const _ArchivedInvoiceBody({
    required this.invoice,
    required this.returns,
    required this.reader,
  });

  final Invoice invoice;
  final List<InvoiceReturn> returns;
  final ArchiveReader reader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    final render = ref.watch(invoiceRenderContextProvider).value;
    final currencies =
        ref.watch(currenciesProvider).value ?? const <Currency>[];
    final voided = invoice.isVoided;
    final reason = invoice.voidReason?.trim() ?? '';

    return ListView(
      key: const ValueKey('archived-invoice-screen'),
      padding: const EdgeInsets.all(16),
      children: [
        if (voided) ...[
          Card(
            key: const ValueKey('archived-invoice-void-banner'),
            margin: EdgeInsets.zero,
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.invoiceVoidMark,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    l10n.invoiceVoidedOn(
                      shortDateFormat(locale)
                          .add_jm()
                          .format(invoice.voidedAt!.toLocal()),
                    ),
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                  if (reason.isNotEmpty)
                    Text(
                      l10n.auditDetailReason(reason),
                      style:
                          TextStyle(color: theme.colorScheme.onErrorContainer),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          l10n.invoiceNoLabel(
            documentNumber(
              formatMinor(invoice.seriesNo, decimals: 0, locale: locale),
              invoice.seriesPrefix,
            ),
          ),
          key: const ValueKey('archived-invoice-number'),
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          shortDateFormat(locale).add_jm().format(invoice.createdAt.toLocal()),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.outline),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _amount(invoice.totalMinor, invoice.currencyCode, currencies, locale),
            key: const ValueKey('archived-invoice-total'),
            maxLines: 1,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color:
                  voided ? theme.colorScheme.outline : theme.colorScheme.primary,
              decoration: voided ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const _ArchiveCopyNotice(),
        const SizedBox(height: 12),
        InvoiceActions(invoice: invoice, copy: true),
        const SizedBox(height: 16),
        if (returns.isNotEmpty)
          Card(
            key: const ValueKey('archived-invoice-returns'),
            margin: const EdgeInsets.only(bottom: 12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child:
                      Text(l10n.returnsTitle, style: theme.textTheme.titleSmall),
                ),
                for (final document in returns)
                  ArchivedReturnTile(
                    document: document,
                    reader: reader,
                    currencies: currencies,
                    showInvoice: false,
                  ),
              ],
            ),
          ),
        if (render != null)
          InvoicePaperPreview(
            key: const ValueKey('archived-invoice-view'),
            invoice: invoice,
            settings: render.settings,
            currencies: render.currencies,
            logo: render.logo,
            isCopy: true,
            maxWidth: 380,
          ),
      ],
    );
  }
}

/// ONE RETURN DOCUMENT OF AN ARCHIVE FILE: the paper, and Print / Share /
/// WhatsApp / Save — marked "ARCHIVE" and "COPY".
class ArchivedReturnScreen extends ConsumerStatefulWidget {
  const ArchivedReturnScreen({
    super.key,
    required this.reader,
    required this.returnId,
  });

  final ArchiveReader reader;
  final int returnId;

  @override
  ConsumerState<ArchivedReturnScreen> createState() =>
      _ArchivedReturnScreenState();
}

class _ArchivedReturnScreenState extends ConsumerState<ArchivedReturnScreen> {
  late final Future<InvoiceReturn?> _data =
      widget.reader.returnDocument(widget.returnId);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final render = ref.watch(invoiceRenderContextProvider).value;
    final currencies =
        ref.watch(currenciesProvider).value ?? const <Currency>[];
    final label = widget.reader.opened.manifest.label;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.archiveFileViewerTitle(localizeDigits(label, locale)),
        ),
      ),
      body: FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return LoadErrorView(snapshot.error!, snapshot.stackTrace);
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final document = snapshot.data;
          if (document == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.returnNotFound, textAlign: TextAlign.center),
              ),
            );
          }
          final paper = returnPaper(document);
          return ListView(
            key: const ValueKey('archived-return-screen'),
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                l10n.returnNoLabel(
                  documentNumber(
                    number(document.seriesNo),
                    document.seriesPrefix,
                  ),
                ),
                key: const ValueKey('archived-return-number'),
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              Text(
                l10n.returnFromInvoice(
                  documentNumber(
                    number(document.invoiceSeriesNo),
                    document.invoiceSeriesPrefix,
                  ),
                ),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.outline),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _amount(
                    document.refundMinor,
                    document.currencyCode,
                    currencies,
                    locale,
                  ),
                  maxLines: 1,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _ArchiveCopyNotice(),
              const SizedBox(height: 12),
              PaperActions(paper: paper, copy: true),
              const SizedBox(height: 16),
              if (render != null)
                LedgerPaperPreview(
                  key: const ValueKey('archived-return-preview'),
                  paper: paper,
                  context_: render,
                  copy: true,
                ),
            ],
          );
        },
      ),
    );
  }
}
