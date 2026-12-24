import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../core/widgets/sideways.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/van.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../products/products_providers.dart' show unitMapProvider;
import '../shifts/shift_providers.dart';
import '../shifts/shift_screen.dart';
import '../shifts/shift_widgets.dart' show expectedHidden;
import '../stock/location_providers.dart';
import '../stock/location_screens.dart';
import '../stock/stock_dialogs.dart';
import '../stock/stock_providers.dart';
import '../stock/stock_text.dart';
import '../stock/stock_widgets.dart';
import '../stock/transfer_screens.dart';
import '../sync/sync_providers.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'van_providers.dart';
import 'van_screens.dart' show VanFigureRow;

/// Opens "End of day" of the van this device sells from — behind
/// `viewStock`. Nothing on a device that sells from another place.
Future<void> openVanDay(BuildContext context) async {
  final navigator = Navigator.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  final van = await container.read(ownVanProvider.future);
  if (van == null || !navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => VanDayScreen(vanId: van.id)),
  );
}

/// THE END OF THE DAY of a van (app 2.0.7, docs/inventory-design.md §16.3),
/// on one page: what was sold, the cash collected, and the goods — what
/// goes back, what is damaged, what stays, what is missing. "End the day"
/// writes it all at once and sends what goes back to the shop, which
/// receives and counts it.
///
/// Every number is this phone's own: nobody has to be reached.
class VanDayScreen extends ConsumerStatefulWidget {
  const VanDayScreen({super.key, required this.vanId});

  final int vanId;

  @override
  ConsumerState<VanDayScreen> createState() => _VanDayScreenState();
}

class _VanDayScreenState extends ConsumerState<VanDayScreen> {
  // Owned by this page for its whole life.
  final _note = TextEditingController();

  /// What was said about a product by hand; every other one is as the books
  /// have it.
  final Map<int, VanCount> _said = {};

  /// The goods stay in the van for tomorrow (off: they go back).
  bool _stays = false;
  int? _to;
  bool _saving = false;

  /// The day is ended; the transfer, when something went back.
  bool _ended = false;
  int? _transfer;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String _unit(int? id) => unitNameOf(ref, id);

  VanCount _countOf(VanDayLine line) {
    // (Said about another number: goods moved since — asked again.)
    final said = _said[line.productId];
    if (said != null && said.expectedThousandths == line.expectedThousandths) {
      return said;
    }
    final left = line.expectedThousandths > 0 ? line.expectedThousandths : 0;
    return VanCount(
      productId: line.productId,
      name: line.name,
      unitName: _unit(line.unitId),
      expectedThousandths: line.expectedThousandths,
      backThousandths: _stays ? 0 : left,
      staysThousandths: _stays ? left : 0,
    );
  }

  /// What "End the day" writes: a product nobody has counted in the van and
  /// nobody said anything about stays uncounted.
  List<VanCount> _counts(List<VanDayLine> lines) => [
        for (final line in lines)
          if (line.isCounted || _said.containsKey(line.productId))
            _countOf(line),
      ];

  Future<void> _change(VanDayLine line) async {
    final said = await showDialog<VanCount>(
      context: context,
      builder: (_) => VanCountDialog(count: _countOf(line)),
    );
    if (said == null || !mounted) return;
    setState(() => _said[line.productId] = said);
  }

  Future<void> _finish(List<VanDayLine> lines, int shopId) async {
    final counts = _counts(lines);
    final uncounted = {
      for (final line in lines)
        if (!line.isCounted) line.productId,
    };
    final back = counts.where((line) => line.backThousandths > 0).length;
    final damaged = counts.where((line) => line.damagedThousandths > 0).length;
    final missing = counts
        .where(
          (line) =>
              line.missingThousandths != 0 ||
              uncounted.contains(line.productId),
        )
        .length;
    final sure = await showDialog<bool>(
      context: context,
      builder: (_) => VanDayConfirmDialog(
        back: back,
        damaged: damaged,
        missing: missing,
      ),
    );
    if (sure != true || !mounted) return;
    String? by;
    for (final (needed, permission) in [
      (true, Permission.transferStock),
      (damaged > 0, Permission.adjustStock),
      (missing > 0, Permission.countStock),
    ]) {
      if (!needed) continue;
      final approval = await authorizeBy(context, permission);
      if (approval == null || !mounted) return;
      by = approval.approvedByName ?? by;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() => _saving = true);
    final done = await runSave<({int? transfer})>(
      context,
      () async => (
        transfer: await container.read(vanRepositoryProvider).endDay(
              vanId: widget.vanId,
              shopId: shopId,
              counts: counts,
              note: _note.text,
              approvedBy: by,
            ),
      ),
      what: 'van end of day',
    );
    if (done != null) container.read(clientRuntimeProvider)?.pushNow();
    refreshStockData(container);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (done != null) {
        _ended = true;
        _transfer = done.transfer;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final van = ref.watch(allPlacesProvider).value?[widget.vanId];
    final day = ref.watch(vanDayProvider(widget.vanId));
    // The names of the units, before the first line is drawn.
    ref.watch(unitMapProvider);
    final lines = day.value;
    final others = [
      for (final place
          in ref.watch(stockPlacesProvider).value ?? const <StockLocation>[])
        if (place.id != widget.vanId) place,
    ];
    final shop = others.any((place) => place.id == _to)
        ? _to
        : (others.where((place) => place.isShop).firstOrNull ??
                others.firstOrNull)
            ?.id;
    final Widget body;
    if (_ended) {
      body = _done(l10n);
    } else if (lines == null) {
      body = day.hasError
          ? LoadErrorView(day.error!, day.stackTrace)
          : const Center(child: CircularProgressIndicator());
    } else {
      body = _page(l10n, lines, others, shop);
    }
    final footer = !_ended &&
        lines != null &&
        (!isSidewaysPhone(context) ||
            MediaQuery.viewInsetsOf(context).bottom == 0);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          van == null
              ? l10n.vanDayTitle
              : '${l10n.vanDayTitle} · ${placeName(l10n, van)}',
        ),
      ),
      body: Column(
        children: [
          Expanded(child: body),
          if (footer)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('van-day-finish'),
                    onPressed: _saving || shop == null
                        ? null
                        : () => _finish(lines, shop),
                    icon: const Icon(Icons.nightlight_outlined),
                    label: Text(l10n.vanDayFinish),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(
        text,
        style: theme.textTheme.titleSmall
            ?.copyWith(color: theme.colorScheme.primary),
      ),
    );
  }

  Widget _page(
    AppLocalizations l10n,
    List<VanDayLine> lines,
    List<StockLocation> others,
    int? shop,
  ) {
    final theme = Theme.of(context);
    final loads = ref.watch(ownLoadsProvider).value ?? const <int>[];
    return ListView(
      key: const ValueKey('van-day'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        if (loads.isNotEmpty)
          Card(
            key: const ValueKey('van-day-waiting'),
            margin: const EdgeInsets.only(bottom: 8),
            color: theme.colorScheme.tertiaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.vanDayWaiting),
                  TextButton(
                    key: const ValueKey('van-day-receive'),
                    onPressed: () => openTransfer(context, loads.first),
                    child: Text(l10n.xfrReceive),
                  ),
                ],
              ),
            ),
          ),
        ..._money(l10n),
        _header(l10n.vanDayGoods),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              l10n.vanDayNothing,
              key: const ValueKey('van-day-empty'),
              style: TextStyle(color: theme.colorScheme.outline),
            ),
          )
        else ...[
          SegmentedButton<bool>(
            key: const ValueKey('van-day-stays'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(l10n.vanDayAllBack)),
              ButtonSegment(value: true, label: Text(l10n.vanDayAllStays)),
            ],
            selected: {_stays},
            onSelectionChanged: (stays) => setState(() => _stays = stays.first),
          ),
          // (With the shop alone there is nothing to choose.)
          if (others.length > 1) ...[
            const SizedBox(height: 12),
            PlaceDropdown(
              key: const ValueKey('van-day-to'),
              label: l10n.vanDayTo,
              value: shop,
              except: widget.vanId,
              onChanged: (id) => setState(() => _to = id),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l10n.vanDayHint, style: theme.textTheme.bodySmall),
          ),
          for (final line in lines) _line(l10n, line),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('van-day-note'),
            controller: _note,
            maxLength: 200,
            decoration: InputDecoration(
              labelText: l10n.noteOptional,
              counterText: '',
            ),
          ),
        ],
      ],
    );
  }

  /// Sold, and the cash collected — which stays off the screen while the
  /// shop closes its shifts blind.
  List<Widget> _money(AppLocalizations l10n) {
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final day = ref
        .watch(vanCashProvider(DeviceGate.isPaired ? DeviceGate.deviceNo : null))
        .value;
    if (day == null) {
      return const [
        Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    final settings = ref.watch(shiftSettingsProvider).value;
    final hidden = featureOn(Feature.shifts) &&
        (settings == null ||
            expectedHidden(settings, ref.watch(userSessionProvider)));
    final count = formatMinor(day.invoiceCount, decimals: 0, locale: locale);
    return [
      VanFigureRow(
        key: const ValueKey('van-day-sold'),
        label: '${l10n.vanFigSold} · '
            '${l10n.vanFigInvoices(day.invoiceCount, count)}',
        value: money(day.salesBaseMinor),
      ),
      if (day.returnsBaseMinor != 0)
        VanFigureRow(
          label: l10n.vanFigReturns,
          value: money(-day.returnsBaseMinor),
        ),
      if (hidden)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            l10n.vanFigCashHidden,
            key: const ValueKey('van-day-cash-hidden'),
          ),
        )
      else ...[
        const Divider(height: 16),
        for (final (label, value) in [
          (l10n.dailySummaryCashSales, day.cashSalesBaseMinor),
          (l10n.dailySummaryCashPayments, day.cashPaymentsBaseMinor),
          (l10n.dailySummaryCashRefunds, -day.cashRefundsBaseMinor),
          (
            l10n.dailySummaryCashExpenses,
            -day.cashExpensesBaseMinor - day.cashSuppliersBaseMinor,
          ),
        ])
          if (value != 0) VanFigureRow(label: label, value: money(value)),
        VanFigureRow(
          key: const ValueKey('van-day-cash'),
          label: l10n.vanFigCash,
          value: money(day.expectedCashBaseMinor),
          strong: true,
        ),
      ],
    ];
  }

  Widget _line(AppLocalizations l10n, VanDayLine line) {
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int qty) => formatQuantity(qty, locale: locale);
    final unit = _unit(line.unitId);
    final open = !line.isCounted && !_said.containsKey(line.productId);
    final count = _countOf(line);
    final missing = count.missingThousandths;
    return ListTile(
      key: ValueKey('van-day-line-${line.productId}'),
      contentPadding: EdgeInsets.zero,
      title: Text(line.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (line.loadedThousandths != 0 || line.soldThousandths != 0)
            Text(
              [
                if (line.loadedThousandths != 0)
                  l10n.vanDayLoaded(number(line.loadedThousandths)),
                if (line.soldThousandths != 0)
                  l10n.vanDaySold(number(line.soldThousandths)),
              ].join(' · '),
            ),
          if (open)
            Text(
              l10n.vanDayUncounted,
              style: TextStyle(color: theme.colorScheme.outline),
            )
          else
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: [
                      if (count.backThousandths > 0)
                        l10n.vanDayBackQty(number(count.backThousandths)),
                      if (count.staysThousandths > 0)
                        l10n.vanDayStaysQty(number(count.staysThousandths)),
                      if (count.damagedThousandths > 0)
                        l10n.vanDayDamagedQty(number(count.damagedThousandths)),
                    ].join(' · '),
                  ),
                  if (missing != 0) ...[
                    if (count.foundThousandths > 0) const TextSpan(text: ' · '),
                    TextSpan(
                      text: missing > 0
                          ? l10n.vanDayMissingQty(number(missing))
                          : l10n.vanDayExtraQty(number(-missing)),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                ],
              ),
              key: ValueKey('van-day-said-${line.productId}'),
            ),
        ],
      ),
      trailing: StockQtyText(
        line.isCounted
            ? stockQty(line.expectedThousandths, unit, locale: locale)
            : '–',
      ),
      onTap: _saving ? null : () => _change(line),
    );
  }

  Widget _done(AppLocalizations l10n) => ListView(
        key: const ValueKey('van-day-done'),
        padding: const EdgeInsets.all(24),
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.vanDayDone,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_transfer != null) ...[
            const SizedBox(height: 4),
            Text(l10n.vanDayDoneBack, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const ValueKey('van-day-transfer'),
              onPressed: () => openTransfer(context, _transfer!),
              icon: const Icon(Icons.receipt_long_outlined),
              label: Text(l10n.xfrPaperTitle),
            ),
          ],
          if (featureOn(Feature.shifts)) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('van-day-shift'),
              onPressed: () => openShiftScreen(context),
              icon: const Icon(Icons.point_of_sale_outlined),
              label: Text(l10n.vanDayToShift),
            ),
          ],
        ],
      );
}

/// WHAT BECAME of one product: goes back, damaged, stays. What is left over
/// is missing — said while typing. Pops the [VanCount].
class VanCountDialog extends ConsumerStatefulWidget {
  const VanCountDialog({super.key, required this.count});

  final VanCount count;

  @override
  ConsumerState<VanCountDialog> createState() => _VanCountDialogState();
}

class _VanCountDialogState extends ConsumerState<VanCountDialog> {
  // Owned by this dialog (dialogs own their controllers).
  late final _back = _field(widget.count.backThousandths);
  late final _damaged = _field(widget.count.damagedThousandths);
  late final _stays = _field(widget.count.staysThousandths);

  static TextEditingController _field(int qty) => TextEditingController(
        text: qty == 0 ? '' : formatQuantity(qty, locale: 'en'),
      );

  @override
  void dispose() {
    _back.dispose();
    _damaged.dispose();
    _stays.dispose();
    super.dispose();
  }

  /// Null = not a quantity.
  static int? _read(TextEditingController field) {
    if (field.text.trim().isEmpty) return 0;
    final qty = parseQuantityThousandths(field.text);
    return qty == null || qty < 0 ? null : qty;
  }

  VanCount? get _count {
    final back = _read(_back);
    final damaged = _read(_damaged);
    final stays = _read(_stays);
    if (back == null || damaged == null || stays == null) return null;
    return widget.count.copyWith(back: back, damaged: damaged, stays: stays);
  }

  void _save() {
    final count = _count;
    if (count != null) Navigator.of(context).pop(count);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final unit = widget.count.unitName ?? '';
    final count = _count;
    final missing = count?.missingThousandths ?? 0;
    String? error(TextEditingController field) =>
        _read(field) == null ? l10n.stkQtyInvalid : null;
    return AlertDialog(
      key: const ValueKey('van-count-dialog'),
      scrollable: true,
      title: Text(widget.count.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.vanDayShould(
              stockQty(widget.count.expectedThousandths, unit, locale: locale),
            ),
          ),
          const SizedBox(height: 8),
          StockQtyField(
            key: const ValueKey('van-count-back'),
            controller: _back,
            label: l10n.vanDayBackField,
            unitName: unit,
            errorText: error(_back),
            onChanged: (_) => setState(() {}),
          ),
          StockQtyField(
            key: const ValueKey('van-count-damaged'),
            controller: _damaged,
            label: l10n.vanDayDamagedField,
            unitName: unit,
            autofocus: false,
            errorText: error(_damaged),
            onChanged: (_) => setState(() {}),
          ),
          StockQtyField(
            key: const ValueKey('van-count-stays'),
            controller: _stays,
            label: l10n.vanDayStaysField,
            unitName: unit,
            autofocus: false,
            errorText: error(_stays),
            onChanged: (_) => setState(() {}),
            onSubmitted: _save,
          ),
          if (count != null && missing != 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                missing > 0
                    ? l10n.vanDayMissingQty(
                        stockQty(missing, unit, locale: locale),
                      )
                    : l10n.vanDayExtraQty(
                        stockQty(-missing, unit, locale: locale),
                      ),
                key: const ValueKey('van-count-missing'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('van-count-save'),
          onPressed: count == null ? null : _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}

/// "End the day?" — what is about to be written. Pops true.
class VanDayConfirmDialog extends ConsumerWidget {
  const VanDayConfirmDialog({
    super.key,
    required this.back,
    required this.damaged,
    required this.missing,
  });

  final int back;
  final int damaged;
  final int missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    return AlertDialog(
      key: const ValueKey('van-day-dialog'),
      scrollable: true,
      title: Text(l10n.vanDayConfirm),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.vanDayConfirmBack(back, number(back))),
          if (damaged > 0) ...[
            const SizedBox(height: 8),
            Text(l10n.vanDayConfirmDamaged(damaged, number(damaged))),
          ],
          if (missing > 0) ...[
            const SizedBox(height: 8),
            Text(l10n.vanDayConfirmMissing(missing, number(missing))),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('van-day-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.vanDayFinish),
        ),
      ],
    );
  }
}

/// THE VAN PHONE'S HOME LINE: a load that waits to be received. No height
/// while there is none, and on every phone that sells from another place.
class HomeVanLoadCard extends ConsumerWidget {
  const HomeVanLoadCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!featureOn(Feature.multiLocation)) return const SizedBox.shrink();
    final loads = ref.watch(ownLoadsProvider).value ?? const <int>[];
    if (loads.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Card(
        key: const ValueKey('home-van-load'),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: Icon(
            Icons.move_to_inbox_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text(
            l10n.vanHomeLoad(
              loads.length,
              formatMinor(loads.length, decimals: 0, locale: locale),
            ),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openTransfer(context, loads.first),
        ),
      ),
    );
  }
}
