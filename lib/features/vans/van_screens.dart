import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/van.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart' show clockProvider;
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../stock/location_providers.dart';
import '../stock/stock_list_screen.dart';
import '../stock/stock_providers.dart';
import '../stock/transfer_screens.dart';
import '../sync/sync_text.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'van_providers.dart';

/// THE VANS (app 2.0.7, docs/inventory-design.md §16): the owner's view of
/// all of them — always with the time of the last contact, because nothing
/// here is newer than that — and one van with what it sold and earned.

/// Opens "Vans" — behind `viewStock`.
Future<void> openVans(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const VansScreen()),
  );
}

/// "LOAD VAN": the list, and the transfer that came of it.
Future<void> loadVan(BuildContext context, int vanId) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.transferStock)) return;
  if (!navigator.mounted) return;
  final id = await navigator.push<int>(
    MaterialPageRoute<int>(builder: (_) => TransferFormScreen.van(vanId: vanId)),
  );
  if (id == null || !navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => TransferDetailScreen(transferId: id),
    ),
  );
}

/// The phone of the van and when it was last heard of. (Only the main
/// device hears the others: a counter says the name alone.)
String vanPhoneText(
  AppLocalizations l10n,
  Van van, {
  required DateTime now,
}) {
  if (van.deviceNo == null) return l10n.vanNoPhone;
  final name = van.deviceName.isEmpty ? '${van.deviceNo}' : van.deviceName;
  if (DeviceGate.isClient || van.deviceNo == DeviceGate.deviceNo) return name;
  final at = van.lastContactAt;
  return at == null
      ? l10n.vanContactNever(name)
      : l10n.vanContact(name, syncAgoText(l10n, at, now: now));
}

class VansScreen extends ConsumerWidget {
  const VansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final vans = ref.watch(vansProvider);
    final list = vans.value;
    final Widget body;
    if (list == null) {
      body = vans.hasError
          ? LoadErrorView(vans.error!, vans.stackTrace)
          : const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            l10n.vanNone,
            key: const ValueKey('vans-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.outline),
          ),
        ),
      );
    } else {
      body = ListView(
        key: const ValueKey('vans-list'),
        padding: EdgeInsets.fromLTRB(
          12,
          8,
          12,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              l10n.vanAsOf,
              key: const ValueKey('vans-as-of'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          for (final van in list) VanCard(van: van),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.vanTitle)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(vansProvider)
            ..invalidate(vanFiguresProvider);
          await ref.read(vansProvider.future);
        },
        child: body,
      ),
    );
  }
}

/// One van on the list: its phone and last contact, what it holds, what
/// waits, what it sold today.
class VanCard extends ConsumerWidget {
  const VanCard({super.key, required this.van});

  final Van van;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final id = van.place.id;
    final figures = ref.watch(allowsProvider(Permission.viewStatistics))
        ? ref.watch(vanFiguresProvider((vanId: id, period: VanPeriod.today)))
            .value
        : null;
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    return Card(
      key: ValueKey('van-$id'),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => VanScreen(vanId: id)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.local_shipping_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      placeName(l10n, van.place),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                vanPhoneText(l10n, van, now: ref.watch(clockProvider)()),
                key: ValueKey('van-contact-$id'),
              ),
              if ((van.pendingUploads ?? 0) > 0)
                Text(l10n.syncUpDevicePending(van.pendingUploads!)),
              Text(
                [
                  van.products == 0
                      ? l10n.vanEmpty
                      : l10n.locReportProducts(
                          van.products,
                          number(van.products),
                        ),
                  if (van.belowZero > 0)
                    l10n.locReportBelowZero(
                      van.belowZero,
                      number(van.belowZero),
                    ),
                ].join(' · '),
              ),
              if (figures != null)
                Text(
                  '${l10n.periodToday}: '
                  '${l10n.vanFigInvoices(figures.invoiceCount, number(figures.invoiceCount))}'
                  ' · ${money(figures.netSalesBaseMinor)}',
                  key: ValueKey('van-today-$id'),
                ),
              VanWaiting(van: van),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  key: ValueKey('van-load-$id'),
                  onPressed: () => loadVan(context, id),
                  icon: const Icon(Icons.outbox_outlined),
                  label: Text(l10n.vanLoad),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What nobody has received yet: loads in the van, goods it brought back.
class VanWaiting extends ConsumerWidget {
  const VanWaiting({super.key, required this.van});

  final Van van;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    Widget row(Key key, String text, String button, int transfer) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(
                Icons.moving_outlined,
                size: 20,
                color: theme.colorScheme.tertiary,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
              TextButton(
                key: key,
                onPressed: () => openTransfer(context, transfer),
                child: Text(button),
              ),
            ],
          ),
        );
    final id = van.place.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (van.onTheWay.isNotEmpty)
          row(
            ValueKey('van-way-$id'),
            l10n.vanLoadsWaiting(
              van.onTheWay.length,
              number(van.onTheWay.length),
            ),
            l10n.expenseDueOpen,
            van.onTheWay.first,
          ),
        if (van.comingBack.isNotEmpty)
          row(
            ValueKey('van-back-$id'),
            l10n.vanBackWaiting(
              van.comingBack.length,
              number(van.comingBack.length),
            ),
            l10n.xfrReceive,
            van.comingBack.first,
          ),
      ],
    );
  }
}

/// ONE VAN: what it sold and — for who may see it — earned and lost in a
/// period, its cash of today, its stock and its transfers.
class VanScreen extends ConsumerStatefulWidget {
  const VanScreen({super.key, required this.vanId});

  final int vanId;

  @override
  ConsumerState<VanScreen> createState() => _VanScreenState();
}

class _VanScreenState extends ConsumerState<VanScreen> {
  VanPeriod _period = VanPeriod.today;

  /// The stock list shows the van — and, back here, again what it showed.
  Future<void> _stock() async {
    final choice = ref.read(stockPlaceChoiceProvider.notifier);
    final before = ref.read(stockPlaceChoiceProvider);
    choice.choose(widget.vanId);
    await openStock(context);
    choice.choose(before);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final money = ref.watch(baseMoneyProvider);
    final vans = ref.watch(vansProvider);
    final van = vans.value
        ?.where((item) => item.place.id == widget.vanId)
        .firstOrNull;
    if (van == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.vanTitle)),
        body: vans.hasError
            ? LoadErrorView(vans.error!, vans.stackTrace)
            : vans.isLoading
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Text(l10n.ledgerEmpty)),
      );
    }
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    final sums = ref.watch(allowsProvider(Permission.viewStatistics));
    final found = ref.watch(
      vanFiguresProvider((vanId: widget.vanId, period: _period)),
    );
    final figures = found.value;
    // (The cash of a phone is its own, wherever it sold from: asked for only
    // when a phone sells from this van.)
    final cash = sums && van.deviceNo != null
        ? ref.watch(vanCashProvider(van.deviceNo)).value
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(placeName(l10n, van.place))),
      body: ListView(
        key: const ValueKey('van-page'),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            vanPhoneText(l10n, van, now: ref.watch(clockProvider)()),
            key: const ValueKey('van-page-contact'),
          ),
          Text(l10n.vanAsOf, style: theme.textTheme.bodySmall),
          VanWaiting(van: van),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('van-page-load'),
                onPressed: () => loadVan(context, widget.vanId),
                icon: const Icon(Icons.outbox_outlined),
                label: Text(l10n.vanLoad),
              ),
              OutlinedButton.icon(
                key: const ValueKey('van-page-stock'),
                onPressed: _stock,
                icon: const Icon(Icons.warehouse_outlined),
                label: Text(l10n.vanOpenStock),
              ),
              OutlinedButton.icon(
                key: const ValueKey('van-page-transfers'),
                onPressed: () => openTransfers(context),
                icon: const Icon(Icons.swap_horiz),
                label: Text(l10n.xfrTitle),
              ),
            ],
          ),
          if (sums) ...[
            const Divider(height: 32),
            SizedBox(
              width: double.infinity,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final period in VanPeriod.values)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          key: ValueKey('van-period-${period.name}'),
                          label: Text(switch (period) {
                            VanPeriod.today => l10n.periodToday,
                            VanPeriod.week => l10n.locReport7,
                            VanPeriod.month => l10n.locReport30,
                          }),
                          selected: _period == period,
                          onSelected: (_) => setState(() => _period = period),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (figures == null)
              found.hasError
                  ? LoadErrorView(found.error!, found.stackTrace)
                  : const Center(child: CircularProgressIndicator())
            else ...[
              VanFigureRow(
                key: const ValueKey('van-fig-sold'),
                label: '${l10n.vanFigSold} · '
                    '${l10n.vanFigInvoices(figures.invoiceCount, number(figures.invoiceCount))}',
                value: money(figures.salesBaseMinor),
              ),
              if (figures.returnsBaseMinor != 0)
                VanFigureRow(
                  label: l10n.vanFigReturns,
                  value: money(-figures.returnsBaseMinor),
                ),
              if (figures.profit case final profit?) ...[
                VanFigureRow(
                  key: const ValueKey('van-fig-profit'),
                  label: l10n.profitGross,
                  value: money(profit.grossProfitBaseMinor),
                ),
                VanFigureRow(
                  key: const ValueKey('van-fig-losses'),
                  label: l10n.vanFigLosses,
                  value: money(-(figures.lossBaseMinor ?? 0)),
                ),
                VanFigureRow(
                  key: const ValueKey('van-fig-net'),
                  label: l10n.vanFigNet,
                  value: money(figures.netBaseMinor ?? 0),
                  strong: true,
                ),
                Text(l10n.vanFigNetHint, style: theme.textTheme.bodySmall),
              ] else if (figures.damagedLines + figures.missingLines > 0)
                VanFigureRow(
                  label: l10n.vanFigLosses,
                  value: l10n.locReportLines(
                    figures.damagedLines + figures.missingLines,
                    number(figures.damagedLines + figures.missingLines),
                  ),
                ),
            ],
            if (cash != null && featureOn(Feature.multiLocation)) ...[
              const Divider(height: 24),
              VanFigureRow(
                key: const ValueKey('van-fig-cash'),
                label: l10n.vanFigCashToday,
                value: money(cash.expectedCashBaseMinor),
                strong: true,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// A label and a figure. The figure is never cut: the label gives way.
class VanFigureRow extends StatelessWidget {
  const VanFigureRow({
    super.key,
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.bold)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.5,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: style),
            ),
          ),
        ],
      ),
    );
  }
}
