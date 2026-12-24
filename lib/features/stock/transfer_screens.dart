import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/logging/error_log.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/sideways.dart';
import '../../data/repositories/transfer_repository.dart';
import '../../data/repositories/van_repository.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/transfer.dart';
import '../../domain/models/van.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../debts/debt_output.dart';
import '../debts/debt_widgets.dart' show formatDay;
import '../invoice/invoice_providers.dart';
import '../invoice/invoice_text.dart';
import '../price_check/price_lookup.dart';
import '../products/products_providers.dart' show unitMapProvider;
import '../sale/sale_providers.dart';
import '../sync/sync_providers.dart';
import '../users/authorize.dart';
import '../vans/van_providers.dart' show vanRepositoryProvider;
import '../vouchers/code_scan_screen.dart';
import 'location_providers.dart';
import 'location_screens.dart';
import 'stock_dialogs.dart';
import 'stock_providers.dart';
import 'stock_text.dart';
import 'stock_widgets.dart';
import 'transfer_paper.dart';

/// TRANSFERS (app 2.0.2, docs/inventory-design.md §10): sent from one place
/// to another; what came is a paper of its own. Behind `viewStock` to look,
/// `transferStock` to send or receive.

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String transferNoText(int number, String? prefix, {int? seriesNo}) =>
    TransferRepository.docNo(number, prefix, seriesNo: seriesNo);

String transferStatusText(AppLocalizations l10n, TransferStatus status) =>
    switch (status) {
      TransferStatus.moved => l10n.xfrStatusMoved,
      TransferStatus.onTheWay => l10n.xfrStatusOnTheWay,
      TransferStatus.short => l10n.xfrStatusShort,
      TransferStatus.received => l10n.xfrStatusReceived,
      TransferStatus.cancelled => l10n.xfrStatusCancelled,
    };

String receiptKindText(AppLocalizations l10n, ReceiptKind kind) =>
    switch (kind) {
      ReceiptKind.received => l10n.xfrKindReceived,
      ReceiptKind.later => l10n.xfrKindLater,
      ReceiptKind.returned => l10n.xfrKindReturned,
      ReceiptKind.lost => l10n.xfrKindLost,
      ReceiptKind.cancelled => l10n.xfrKindCancelled,
    };

/// What a refusal of [TransferRepository] says.
String transferRefusalText(AppLocalizations l10n, Object error) {
  if (error is! TransferException) return l10n.saveFailedGeneric;
  return switch (error.refusal) {
    TransferRefusal.places => l10n.xfrRefusedPlaces,
    TransferRefusal.empty => l10n.xfrRefusedEmpty,
    TransferRefusal.alreadyDone => l10n.xfrAlreadyDone(
      receiptKindText(l10n, error.receipt?.kind ?? ReceiptKind.received),
      (error.receipt?.deviceName ?? '').trim().isEmpty
          ? '—'
          : error.receipt!.deviceName!.trim(),
    ),
    TransferRefusal.tooMuch => l10n.xfrRefusedTooMuch,
    TransferRefusal.notOpen => l10n.xfrRefusedNotOpen,
  };
}

/// Opens the transfers — behind `viewStock`.
Future<void> openTransfers(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const TransfersScreen()),
  );
}

Future<void> openTransfer(BuildContext context, int id) => Navigator.of(context)
    .push(
      MaterialPageRoute<void>(
        builder: (_) => TransferDetailScreen(transferId: id),
      ),
    );

/// THE TRANSFERS, newest first; "Waiting" shows what is still on the way.
class TransfersScreen extends ConsumerStatefulWidget {
  const TransfersScreen({super.key, this.open = true});

  final bool open;

  @override
  ConsumerState<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends ConsumerState<TransfersScreen> {
  late bool _open = widget.open;
  int _limit = TransferRepository.pageSize;

  Future<void> _send() async {
    final navigator = Navigator.of(context);
    if (!await authorize(context, Permission.transferStock)) return;
    if (!navigator.mounted) return;
    final id = await navigator.push<int>(
      MaterialPageRoute<int>(builder: (_) => const TransferFormScreen()),
    );
    if (id == null || !mounted) return;
    await openTransfer(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final places = ref.watch(allPlacesProvider).value ?? const {};
    final locale = ref.watch(appLocaleProvider).languageCode;
    final list = ref.watch(transferListProvider((open: _open, limit: _limit)));
    final items = list.value;
    final Widget body;
    if (items == null && list.hasError) {
      body = LoadErrorView(list.error!, list.stackTrace);
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _open ? l10n.xfrNoneWaiting : l10n.xfrNone,
            key: const ValueKey('transfers-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      );
    } else {
      body = ListView.builder(
        key: const ValueKey('transfers-list'),
        padding: EdgeInsets.only(
          bottom: 88 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          if (index == items.length - 1 && items.length >= _limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && items.length >= _limit) {
                setState(() => _limit += TransferRepository.pageSize);
              }
            });
          }
          final item = items[index];
          final waiting =
              item.status == TransferStatus.onTheWay ||
              item.status == TransferStatus.short;
          return ListTile(
            key: ValueKey('transfer-${item.id}'),
            leading: Icon(
              waiting ? Icons.moving_outlined : Icons.swap_horiz,
              color: waiting ? theme.colorScheme.tertiary : null,
            ),
            title: Text(
              '${placeNameOf(l10n, places, item.fromId)} → '
              '${placeNameOf(l10n, places, item.toId)}',
            ),
            subtitle: Text(
              [
                transferNoText(
                  item.transferNo,
                  item.seriesPrefix,
                  seriesNo: item.seriesNo,
                ),
                formatInvoiceDateTime(item.sentAt.toLocal(), locale: locale),
                transferStatusText(l10n, item.status),
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openTransfer(context, item.id),
          );
        },
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.xfrTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('transfer-send'),
        heroTag: null,
        onPressed: _send,
        icon: const Icon(Icons.send_outlined),
        label: Text(l10n.xfrSend),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SegmentedButton<bool>(
              key: const ValueKey('transfers-filter'),
              segments: [
                ButtonSegment(value: true, label: Text(l10n.xfrWaiting)),
                ButtonSegment(value: false, label: Text(l10n.filterAll)),
              ],
              selected: {_open},
              onSelectionChanged: (open) => setState(() {
                _open = open.first;
                _limit = TransferRepository.pageSize;
              }),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

// ---- Sending ---------------------------------------------------------------------

/// "SEND": from, to, the goods. Pops the id of the transfer.
class TransferFormScreen extends ConsumerStatefulWidget {
  const TransferFormScreen({super.key, this.toId}) : loadsVan = false;

  /// "LOAD VAN" [vanId] (app 2.0.7, §16): the same page with the van as its
  /// end. The list can start from what the van sold today, on its last day
  /// of work, or from its last load; each line says what is there at both
  /// ends.
  const TransferFormScreen.van({super.key, required int vanId})
      : toId = vanId,
        loadsVan = true;

  /// Where it goes, when it is known (the low stock's "move 24").
  final int? toId;
  final bool loadsVan;

  @override
  ConsumerState<TransferFormScreen> createState() => _TransferFormScreenState();
}

class _TransferFormScreenState extends ConsumerState<TransferFormScreen> {
  // Owned by this page for its whole life.
  final _search = TextEditingController();
  final _note = TextEditingController();

  int? _from;
  late int? _to = widget.toId;
  final List<TransferDraftLine> _lines = [];
  List<Product> _matches = const [];
  int _request = 0;
  bool _saving = false;

  /// "Load van": what was put on the list by hand and stays when it is
  /// filled in from something else; the last day before today on which the
  /// van sold; what is there at the two ends, by product.
  final Set<int> _byHand = {};
  DateTime? _lastDay;
  Map<int, StockOnHand> _inVan = const {};
  Map<int, StockOnHand> _atSender = const {};

  @override
  void initState() {
    super.initState();
    final container = ProviderScope.containerOf(context, listen: false);
    container.read(stockPlaceProvider.future).then((here) {
      if (!mounted || _from != null || here == null) return;
      setState(() => _from = here.id == _to ? null : here.id);
      if (widget.loadsVan) _readHave();
    });
    if (widget.loadsVan) {
      final now = container.read(clockProvider)();
      container
          .read(vanRepositoryProvider)
          .lastSaleBefore(widget.toId!, DateTime(now.year, now.month, now.day))
          .then((at) {
        if (!mounted || at == null) return;
        final day = at.toLocal();
        setState(() => _lastDay = DateTime(day.year, day.month, day.day));
      });
    }
  }

  /// "Load van": what the van and the sender have of the products listed.
  Future<void> _readHave() async {
    if (!widget.loadsVan) return;
    final ids = [for (final line in _lines) line.productId];
    final from = _from;
    final stock = ref.read(stockRepositoryProvider);
    final inVan = await stock.stockOf(ids, locationId: widget.toId!);
    final atSender = from == null
        ? const <int, StockOnHand>{}
        : await stock.stockOf(ids, locationId: from);
    if (!mounted || from != _from) return;
    setState(() {
      _inVan = inVan;
      _atSender = atSender;
    });
  }

  /// Fills the list with [read]; what was added by hand stays as it is.
  Future<void> _fill(Future<List<VanGoods>> Function(VanRepository) read)
      async {
    final l10n = AppLocalizations.of(context);
    final language = ref.read(appLocaleProvider).languageCode;
    final stock = ref.read(stockRepositoryProvider);
    final unitsRead = ref.read(unitMapProvider.future);
    final goods = await read(ref.read(vanRepositoryProvider));
    // (Only what is counted at all can be sent.)
    final tracked = await stock.stockOf(
      [for (final item in goods) item.productId],
      locationId: widget.toId!,
    );
    final units = await unitsRead;
    if (!mounted) return;
    final own = [
      for (final line in _lines)
        if (_byHand.contains(line.productId)) line,
    ];
    final filled = [
      for (final item in goods)
        if (tracked.containsKey(item.productId) &&
            !_byHand.contains(item.productId))
          TransferDraftLine(
            productId: item.productId,
            productName: item.name,
            qtyThousandths: item.qtyThousandths,
            baseQtyThousandths: item.qtyThousandths,
            unitName: units[item.unitId]?.nameFor(language),
            baseUnitName: units[item.unitId]?.nameFor(language),
          ),
    ];
    if (filled.isEmpty) {
      _say(context, l10n.vanFillNothing);
      return;
    }
    _search.clear();
    _request++;
    setState(() {
      _matches = const [];
      _lines
        ..clear()
        ..addAll(own)
        ..addAll(filled);
    });
    await _readHave();
  }

  void _fillDay(DateTime day) => _fill(
        (vans) => vans.soldGoods(
          widget.toId!,
          from: day,
          to: DateTime(day.year, day.month, day.day + 1),
        ),
      );

  /// "in the van 3 · at the sender 40"; "–" = not counted there.
  String _haveText(TransferDraftLine line, AppLocalizations l10n, String locale) {
    String qty(StockOnHand? stock) => stock == null || !stock.isCounted
        ? '–'
        : formatQuantity(stock.qtyThousandths, locale: locale);
    return l10n.vanLineHave(
      qty(_inVan[line.productId]),
      qty(_atSender[line.productId]),
    );
  }

  bool _tooFew(TransferDraftLine line) {
    final stock = _atSender[line.productId];
    return stock != null &&
        stock.isCounted &&
        stock.qtyThousandths < line.baseQtyThousandths;
  }

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    super.dispose();
  }

  bool _isYesterday(DateTime day) {
    final now = ref.read(clockProvider)();
    return day == DateTime(now.year, now.month, now.day - 1);
  }

  Future<void> _typed(String raw) async {
    final request = ++_request;
    if (cleanSaleQuery(raw).isEmpty) {
      setState(() => _matches = const []);
      return;
    }
    final results = await searchForSale(
      ref.read(productRepositoryProvider),
      raw,
    );
    if (!mounted || request != _request) return;
    setState(() => _matches = results.products);
  }

  Future<void> _scan() async {
    final scanned = await scanOneBarcode(context);
    if (scanned == null || !mounted) return;
    final found = await lookUpPrice(
      products: ref.read(productRepositoryProvider),
      pricing: ref.read(pricingRepositoryProvider),
      raw: scanned,
    );
    if (!mounted) return;
    switch (found) {
      case PriceLookupFound(:final product):
        await _add(product);
      case PriceLookupMatches(:final products):
        setState(() => _matches = products);
      case PriceLookupNotFound():
        _say(context, AppLocalizations.of(context).stkNotFound);
    }
  }

  Future<void> _add(Product product) async {
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    final from = _from;
    final unit = unitNameOf(ref, product.unitId);
    int? have;
    if (from != null) {
      final stock = (await ref.read(stockRepositoryProvider).stockOf([
        product.id!,
      ], locationId: from))[product.id!];
      if (!mounted) return;
      if (stock == null) {
        _say(context, l10n.stkNotTracked(product.name));
        return;
      }
      if (stock.isCounted) have = stock.qtyThousandths;
    }
    final index = _lines.indexWhere((line) => line.productId == product.id);
    final qty = await showDialog<int>(
      context: context,
      builder: (_) => TransferQtyDialog(
        name: product.name,
        unitName: unit,
        have: have == null ? null : stockQty(have, unit, locale: locale),
        qtyThousandths: index < 0 ? null : _lines[index].baseQtyThousandths,
      ),
    );
    if (qty == null || !mounted) return;
    _search.clear();
    setState(() {
      _matches = const [];
      final line = TransferDraftLine(
        productId: product.id!,
        productName: product.name,
        qtyThousandths: qty,
        baseQtyThousandths: qty,
        unitName: unit,
        baseUnitName: unit,
      );
      if (index >= 0) {
        if (qty == 0) {
          _lines.removeAt(index);
        } else {
          _lines[index] = line;
        }
      } else if (qty > 0) {
        _lines.insert(0, line);
      }
      qty > 0 ? _byHand.add(product.id!) : _byHand.remove(product.id);
    });
    await _readHave();
  }

  Future<void> _save() async {
    final from = _from;
    final to = _to;
    final l10n = AppLocalizations.of(context);
    if (from == null || to == null || from == to) {
      _say(context, l10n.xfrRefusedPlaces);
      return;
    }
    if (_lines.isEmpty) {
      _say(context, l10n.xfrRefusedEmpty);
      return;
    }
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    try {
      final id = await container
          .read(transferRepositoryProvider)
          .send(
            fromId: from,
            toId: to,
            lines: List.of(_lines.reversed),
            note: _note.text,
          );
      container.read(clientRuntimeProvider)?.pushNow();
      refreshStockData(container);
      refreshPlaceData(container);
      navigator.pop(id);
    } on Object catch (error, stack) {
      if (mounted) setState(() => _saving = false);
      if (error is TransferException) {
        if (mounted) _say(context, transferRefusalText(l10n, error));
      } else if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'transfer send');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final theme = Theme.of(context);
    // Sideways with the keyboard up the page has 80 dp: the rows above the
    // list fold away (see [FoldingColumn]) and "Send" waits for the
    // keyboard to go down.
    final footer =
        !isSidewaysPhone(context) ||
        MediaQuery.viewInsetsOf(context).bottom == 0;
    return Scaffold(
      appBar: AppBar(title: Text(widget.loadsVan ? l10n.vanLoad : l10n.xfrSend)),
      body: FoldingColumn(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: PlaceDropdown(
                    key: const ValueKey('transfer-from'),
                    known: true,
                    label: l10n.xfrFrom,
                    value: _from,
                    except: _to,
                    onChanged: (id) {
                      setState(() => _from = id);
                      _readHave();
                    },
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward),
                ),
                Expanded(
                  child: PlaceDropdown(
                    key: const ValueKey('transfer-to'),
                    label: l10n.xfrTo,
                    value: _to,
                    except: _from,
                    enabled: !widget.loadsVan,
                    onChanged: (id) => setState(() => _to = id),
                  ),
                ),
              ],
            ),
          ),
          if (widget.loadsVan)
            SizedBox(
              width: double.infinity,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Row(
                  children: [
                    if (_lastDay case final day?) ...[
                      ActionChip(
                        key: const ValueKey('van-fill-day'),
                        avatar: const Icon(Icons.history, size: 18),
                        label: Text(
                          _isYesterday(day)
                              ? l10n.vanFillYesterday
                              : l10n.vanFillDay(formatDay(day, locale)),
                        ),
                        onPressed: () => _fillDay(day),
                      ),
                      const SizedBox(width: 8),
                    ],
                    ActionChip(
                      key: const ValueKey('van-fill-today'),
                      avatar: const Icon(Icons.today_outlined, size: 18),
                      label: Text(l10n.vanFillToday),
                      onPressed: () {
                        final now = ref.read(clockProvider)();
                        _fillDay(DateTime(now.year, now.month, now.day));
                      },
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      key: const ValueKey('van-fill-last'),
                      avatar: const Icon(
                        Icons.local_shipping_outlined,
                        size: 18,
                      ),
                      label: Text(l10n.vanFillLast),
                      onPressed: () =>
                          _fill((vans) => vans.lastLoad(widget.toId!)),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('transfer-search'),
                    controller: _search,
                    onChanged: _typed,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.searchProductsHint,
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                if (featureOn(Feature.barcode)) ...[
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const ValueKey('transfer-scan'),
                    tooltip: l10n.scanBarcodeTitle,
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scan,
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _matches.isNotEmpty
                ? ListView(
                    key: const ValueKey('transfer-matches'),
                    children: [
                      for (final product in _matches)
                        ListTile(
                          key: ValueKey('transfer-match-${product.id}'),
                          title: Text(product.name),
                          onTap: () => _add(product),
                        ),
                    ],
                  )
                : ListView(
                    key: const ValueKey('transfer-lines'),
                    padding: const EdgeInsets.only(bottom: 16),
                    children: [
                      if (_lines.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            widget.loadsVan
                                ? l10n.vanLoadHint
                                : l10n.xfrAddHint,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: theme.colorScheme.outline),
                          ),
                        ),
                      for (final line in _lines)
                        ListTile(
                          key: ValueKey('transfer-line-${line.productId}'),
                          title: Text(line.productName),
                          subtitle: widget.loadsVan
                              ? Text(
                                  _haveText(line, l10n, locale),
                                  key: ValueKey('van-have-${line.productId}'),
                                  style: _tooFew(line)
                                      ? TextStyle(
                                          color: theme.colorScheme.error,
                                        )
                                      : null,
                                )
                              : null,
                          trailing: StockQtyText(
                            stockQty(
                              line.baseQtyThousandths,
                              line.baseUnitName,
                              locale: locale,
                            ),
                          ),
                          onTap: () async {
                            final product = await ref
                                .read(productRepositoryProvider)
                                .getById(line.productId);
                            if (product != null && mounted) {
                              await _add(product);
                            }
                          },
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: TextField(
                          key: const ValueKey('transfer-note'),
                          controller: _note,
                          maxLength: 200,
                          decoration: InputDecoration(
                            labelText: l10n.noteOptional,
                            counterText: '',
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (footer)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('transfer-save'),
                    onPressed: _saving || _lines.isEmpty ? null : _save,
                    icon: const Icon(Icons.send_outlined),
                    label: Text(
                      l10n.xfrSendCount(
                        _lines.length,
                        formatMinor(_lines.length, decimals: 0, locale: locale),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "How many?" of one product of a transfer — 0 takes it off. Pops the
/// quantity in thousandths.
class TransferQtyDialog extends StatefulWidget {
  const TransferQtyDialog({
    super.key,
    required this.name,
    required this.unitName,
    this.have,
    this.qtyThousandths,
    this.title,
  });

  final String name;
  final String unitName;

  /// What there is at the sending place, as it is read.
  final String? have;
  final int? qtyThousandths;
  final String? title;

  @override
  State<TransferQtyDialog> createState() => _TransferQtyDialogState();
}

class _TransferQtyDialogState extends State<TransferQtyDialog> {
  late final _qty = TextEditingController(
    text: widget.qtyThousandths == null
        ? ''
        : formatQuantity(widget.qtyThousandths!, locale: 'en'),
  );
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  void _save() {
    final qty = parseQuantityThousandths(_qty.text);
    if (qty == null || qty < 0) {
      setState(() => _error = AppLocalizations.of(context).stkQtyInvalid);
      return;
    }
    Navigator.of(context).pop(qty);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('transfer-qty-dialog'),
      scrollable: true,
      title: Text(widget.title ?? l10n.xfrHowMany),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: theme.textTheme.titleMedium),
          if (widget.have != null)
            Text(
              l10n.xfrThereIs(widget.have!),
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          const SizedBox(height: 12),
          StockQtyField(
            key: const ValueKey('transfer-qty'),
            controller: _qty,
            label: l10n.xfrQty,
            unitName: widget.unitName,
            errorText: _error,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: _save,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('transfer-qty-save'),
          onPressed: _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

// ---- One transfer -------------------------------------------------------------------

/// ONE TRANSFER: where it went, what came, what is still on the way, and
/// what can be said about it now.
class TransferDetailScreen extends ConsumerStatefulWidget {
  const TransferDetailScreen({super.key, required this.transferId});

  final int transferId;

  @override
  ConsumerState<TransferDetailScreen> createState() =>
      _TransferDetailScreenState();
}

class _TransferDetailScreenState extends ConsumerState<TransferDetailScreen> {
  bool _busy = false;

  /// A connected counter asks the main device first — five seconds at most
  /// — and takes what it has: a transfer received a moment ago on another
  /// device is seen here (§10).
  Future<void> _askFirst(ProviderContainer container) async {
    final client = DeviceGate.isClient
        ? container.read(clientRuntimeProvider)
        : null;
    if (client == null || !client.isConnected) return;
    final uuid = await container
        .read(transferRepositoryProvider)
        .uuidOf(widget.transferId);
    if (uuid == null) return;
    await client.askTransfer(uuid);
  }

  Future<void> _paper(ReceiptKind kind, {Map<int, int> qty = const {}}) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final transfers = container.read(transferRepositoryProvider);
    setState(() => _busy = true);
    try {
      if (kind.opens) await _askFirst(container);
      switch (kind) {
        case ReceiptKind.received:
          await transfers.receive(widget.transferId, qty);
        case ReceiptKind.cancelled:
          await transfers.cancel(widget.transferId);
        case ReceiptKind.later || ReceiptKind.returned || ReceiptKind.lost:
          await transfers.resolve(widget.transferId, kind, qty);
      }
      container.read(clientRuntimeProvider)?.pushNow();
      if (mounted) _say(context, l10n.xfrSaved(receiptKindText(l10n, kind)));
    } on Object catch (error, stack) {
      if (error is TransferException) {
        if (mounted) _say(context, transferRefusalText(l10n, error));
      } else if (isDeviceRefusal(error)) {
        if (mounted) _say(context, deviceRefusalText(l10n, error));
      } else {
        reportError(error, stack, context: 'transfer paper');
        if (mounted) _say(context, l10n.saveFailedGeneric);
      }
    } finally {
      refreshStockData(container);
      refreshPlaceData(container);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _receive(StockTransfer transfer, ReceiptKind kind) async {
    if (!await authorize(context, Permission.transferStock) || !mounted) {
      return;
    }
    if (kind == ReceiptKind.cancelled) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (_) => const TransferCancelDialog(),
      );
      if (sure != true || !mounted) return;
      await _paper(kind);
      return;
    }
    final qty = await Navigator.of(context).push<Map<int, int>>(
      MaterialPageRoute<Map<int, int>>(
        builder: (_) => TransferReceiveScreen(transfer: transfer, kind: kind),
      ),
    );
    if (qty == null || !mounted) return;
    await _paper(kind, qty: qty);
  }

  void _showPaper(StockTransfer transfer, Map<int, StockLocation> places) {
    final l10n = AppLocalizations.of(context);
    final language = ref.read(appLocaleProvider).languageCode;
    final words = lookupAppLocalizations(Locale(language));
    final paper = TransferPaper(
      no: transfer.seriesNo ?? transfer.transferNo,
      prefix: transfer.seriesPrefix,
      at: transfer.sentAt.toLocal(),
      from: placeNameOf(words, places, transfer.fromId),
      to: placeNameOf(words, places, transfer.toId),
      language: language,
      userName: transfer.userName,
      note: transfer.note,
      cancelled: transfer.status == TransferStatus.cancelled,
      lines: [
        for (final line in transfer.lines)
          TransferPaperLine(
            name: line.productName,
            qtyThousandths: line.baseQtyThousandths,
            unitName: line.baseUnitName,
          ),
      ],
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransferPaperScreen(
          title: l10n.xfrPaperTitle,
          paper: transferPaper(paper),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final places = ref.watch(allPlacesProvider).value ?? const {};
    final found = ref.watch(transferProvider(widget.transferId));
    final transfer = found.value;
    if (transfer == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.xfrTitle)),
        body: found.hasError
            ? LoadErrorView(found.error!, found.stackTrace)
            : found.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Center(child: Text(l10n.ledgerEmpty)),
      );
    }
    String qty(int thousandths, String? unit) =>
        stockQty(thousandths, unit, locale: locale);
    final waiting = transfer.onTheWayThousandths > 0;
    final opening = transfer.opening;
    final mayFollowUp = opening?.kind == ReceiptKind.received && waiting;
    final actions = <Widget>[
      if (transfer.needsReceipt && opening == null) ...[
        FilledButton.icon(
          key: const ValueKey('transfer-receive'),
          onPressed: _busy
              ? null
              : () => _receive(transfer, ReceiptKind.received),
          icon: const Icon(Icons.inventory_outlined),
          label: Text(l10n.xfrReceive),
        ),
        OutlinedButton.icon(
          key: const ValueKey('transfer-cancel'),
          onPressed: _busy
              ? null
              : () => _receive(transfer, ReceiptKind.cancelled),
          icon: const Icon(Icons.undo),
          label: Text(l10n.xfrCancel),
        ),
      ],
      if (mayFollowUp) ...[
        OutlinedButton(
          key: const ValueKey('transfer-later'),
          onPressed: _busy ? null : () => _receive(transfer, ReceiptKind.later),
          child: Text(l10n.xfrKindLater),
        ),
        OutlinedButton(
          key: const ValueKey('transfer-returned'),
          onPressed: _busy
              ? null
              : () => _receive(transfer, ReceiptKind.returned),
          child: Text(l10n.xfrKindReturned),
        ),
        OutlinedButton(
          key: const ValueKey('transfer-lost'),
          onPressed: _busy ? null : () => _receive(transfer, ReceiptKind.lost),
          child: Text(l10n.xfrKindLost),
        ),
      ],
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          transferNoText(
            transfer.transferNo,
            transfer.seriesPrefix,
            seriesNo: transfer.seriesNo,
          ),
        ),
        actions: [
          IconButton(
            key: const ValueKey('transfer-paper'),
            tooltip: l10n.xfrPaperTitle,
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => _showPaper(transfer, places),
          ),
        ],
      ),
      body: ListView(
        key: const ValueKey('transfer-detail'),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            '${placeNameOf(l10n, places, transfer.fromId)} → '
            '${placeNameOf(l10n, places, transfer.toId)}',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            [
              formatInvoiceDateTime(transfer.sentAt.toLocal(), locale: locale),
              if ((transfer.userName ?? '').isNotEmpty) transfer.userName!,
              transferStatusText(l10n, transfer.status),
            ].join(' · '),
            key: const ValueKey('transfer-status'),
          ),
          if ((transfer.note ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(transfer.note!),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
          const Divider(height: 24),
          for (final line in transfer.lines)
            ListTile(
              key: ValueKey('transfer-item-${line.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(line.productName),
              subtitle: transfer.needsReceipt
                  ? Text(
                      [
                        l10n.xfrSentQty(
                          qty(line.baseQtyThousandths, line.baseUnitName),
                        ),
                        if (line.receivedThousandths > 0)
                          l10n.xfrReceivedQty(
                            qty(line.receivedThousandths, line.baseUnitName),
                          ),
                        if (line.onTheWayThousandths > 0)
                          l10n.xfrWayQty(
                            qty(line.onTheWayThousandths, line.baseUnitName),
                          ),
                        if (line.extraThousandths > 0)
                          l10n.xfrExtraQty(
                            qty(line.extraThousandths, line.baseUnitName),
                          ),
                        if (line.returnedThousandths > 0)
                          l10n.xfrBackQty(
                            qty(line.returnedThousandths, line.baseUnitName),
                          ),
                        if (line.lostThousandths > 0)
                          l10n.xfrLostQty(
                            qty(line.lostThousandths, line.baseUnitName),
                          ),
                      ].join(' · '),
                    )
                  : null,
              trailing: StockQtyText(
                qty(line.baseQtyThousandths, line.baseUnitName),
              ),
            ),
          if (transfer.receipts.isNotEmpty) ...[
            const Divider(height: 24),
            Text(
              l10n.xfrPapers,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            for (final receipt in transfer.receipts)
              ListTile(
                key: ValueKey('transfer-receipt-${receipt.id}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  receipt.undone ? Icons.block : Icons.description_outlined,
                  color: receipt.undone ? theme.colorScheme.error : null,
                ),
                title: Text(
                  receiptKindText(l10n, receipt.kind),
                  style: receipt.undone
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
                subtitle: Text(
                  [
                    formatInvoiceDateTime(
                      receipt.receivedAt.toLocal(),
                      locale: locale,
                    ),
                    if ((receipt.userName ?? '').isNotEmpty) receipt.userName!,
                    if ((receipt.deviceName ?? '').isNotEmpty)
                      receipt.deviceName!,
                    if (receipt.undone) l10n.xfrUndone,
                  ].join(' · '),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// "Cancel the transfer?" — everything goes back to the sender. Pops true.
class TransferCancelDialog extends StatelessWidget {
  const TransferCancelDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      key: const ValueKey('transfer-cancel-dialog'),
      scrollable: true,
      title: Text(l10n.xfrCancelTitle),
      content: Text(l10n.xfrCancelText),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('transfer-cancel-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.xfrCancel),
        ),
      ],
    );
  }
}

/// WHAT REALLY CAME (or, after that, what came later / never left / is
/// lost): one number per line, filled in with what is expected. Pops line
/// id → quantity.
class TransferReceiveScreen extends ConsumerStatefulWidget {
  const TransferReceiveScreen({
    super.key,
    required this.transfer,
    required this.kind,
  });

  final StockTransfer transfer;
  final ReceiptKind kind;

  @override
  ConsumerState<TransferReceiveScreen> createState() =>
      _TransferReceiveScreenState();
}

class _TransferReceiveScreenState extends ConsumerState<TransferReceiveScreen> {
  late final Map<int, TextEditingController> _qty = {
    for (final line in widget.transfer.lines)
      if (_expected(line) > 0 || widget.kind == ReceiptKind.received)
        line.id: TextEditingController(
          text: formatQuantity(_expected(line), locale: 'en'),
        ),
  };
  final Set<int> _bad = {};

  int _expected(TransferLine line) => widget.kind == ReceiptKind.received
      ? line.baseQtyThousandths
      : line.onTheWayThousandths;

  @override
  void dispose() {
    for (final controller in _qty.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _done() {
    final out = <int, int>{};
    _bad.clear();
    for (final line in widget.transfer.lines) {
      final controller = _qty[line.id];
      if (controller == null) continue;
      final text = controller.text.trim();
      final qty = text.isEmpty ? 0 : parseQuantityThousandths(text);
      final max = widget.kind == ReceiptKind.received ? null : _expected(line);
      if (qty == null || qty < 0 || (max != null && qty > max)) {
        _bad.add(line.id);
        continue;
      }
      out[line.id] = qty;
    }
    if (_bad.isNotEmpty) {
      setState(() {});
      return;
    }
    Navigator.of(context).pop(out);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final lines = [
      for (final line in widget.transfer.lines)
        if (_qty.containsKey(line.id)) line,
    ];
    final save = SizedBox(
      width: double.infinity,
      child: FilledButton(
        key: const ValueKey('transfer-receive-save'),
        onPressed: _done,
        child: Text(l10n.save),
      ),
    );
    // Sideways the page is too low for a bar at its foot over fields that
    // take the keyboard: "Save" is the last row of the list.
    final sideways = isSidewaysPhone(context);
    return Scaffold(
      appBar: AppBar(title: Text(receiptKindText(l10n, widget.kind))),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey('transfer-receive-lines'),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(switch (widget.kind) {
                    ReceiptKind.received => l10n.xfrReceiveHint,
                    ReceiptKind.later => l10n.xfrLaterHint,
                    ReceiptKind.returned => l10n.xfrReturnedHint,
                    _ => l10n.xfrLostHint,
                  }),
                ),
                for (final line in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          line.productName,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          widget.kind == ReceiptKind.received
                              ? l10n.xfrSentQty(
                                  stockQty(
                                    line.baseQtyThousandths,
                                    line.baseUnitName,
                                    locale: locale,
                                  ),
                                )
                              : l10n.xfrWayQty(
                                  stockQty(
                                    line.onTheWayThousandths,
                                    line.baseUnitName,
                                    locale: locale,
                                  ),
                                ),
                        ),
                        StockQtyField(
                          key: ValueKey('transfer-receive-${line.id}'),
                          controller: _qty[line.id]!,
                          label: l10n.xfrQty,
                          unitName: line.baseUnitName ?? '',
                          autofocus: false,
                          errorText: _bad.contains(line.id)
                              ? l10n.stkQtyInvalid
                              : null,
                        ),
                      ],
                    ),
                  ),
                if (sideways) SafeArea(top: false, child: save),
              ],
            ),
          ),
          if (!sideways)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: save,
              ),
            ),
        ],
      ),
    );
  }
}

/// The transfer as a paper, with Print / Share / WhatsApp above it.
class TransferPaperScreen extends ConsumerWidget {
  const TransferPaperScreen({
    super.key,
    required this.title,
    required this.paper,
  });

  final String title;
  final LedgerPaper paper;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final render = ref.watch(invoiceRenderContextProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        key: const ValueKey('transfer-paper-page'),
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          PaperActions(paper: paper),
          const SizedBox(height: 16),
          if (render != null)
            LedgerPaperPreview(
              key: const ValueKey('transfer-paper-preview'),
              paper: paper,
              context_: render,
            ),
        ],
      ),
    );
  }
}

/// THE MAIN DEVICE'S HOME LINE: transfers that were not received for three
/// days (§10). No height while there are none.
class HomeForgottenTransfersCard extends ConsumerWidget {
  const HomeForgottenTransfersCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.multiLocation)) return const SizedBox.shrink();
    final forgotten = ref.watch(forgottenTransfersProvider).value ?? const [];
    if (forgotten.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        key: const ValueKey('home-forgotten-transfers'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: Icon(Icons.moving_outlined, color: theme.colorScheme.error),
          title: Text(
            l10n.xfrHomeForgotten(
              forgotten.length,
              formatMinor(forgotten.length, decimals: 0, locale: locale),
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => forgotten.length == 1
              ? openTransfer(context, forgotten.first.id)
              : openTransfers(context),
        ),
      ),
    );
  }
}
