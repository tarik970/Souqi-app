import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/device_gate.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/widgets/load_error_view.dart';
import '../../data/repositories/place_reports.dart';
import '../../domain/models/permission.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customers_providers.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../debts/debt_widgets.dart' show formatDay;
import '../sync/sync_providers.dart';
import '../sync/sync_text.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'location_providers.dart';
import 'location_screens.dart';
import 'stock_text.dart';

/// Opens the report of the places — behind `viewStock`.
Future<void> openPlaceReport(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const PlaceReportScreen()),
  );
}

/// How far back the movements and losses go.
enum PlaceReportPeriod { week, month, quarter }

typedef _PeriodKey = ({PlaceReportPeriod period, int? locationId});

({DateTime from, DateTime to}) _range(PlaceReportPeriod period, DateTime now) {
  final days = switch (period) {
    PlaceReportPeriod.week => 7,
    PlaceReportPeriod.month => 30,
    PlaceReportPeriod.quarter => 90,
  };
  final end = DateTime(now.year, now.month, now.day + 1);
  return (from: end.subtract(Duration(days: days)), to: end);
}

final _stockPerPlaceProvider =
    FutureProvider.autoDispose<List<PlaceStockLine>>((ref) async {
  final lines = await ref.watch(placeReportsProvider).stockPerPlace();
  if (!DeviceGate.isField) return lines;
  // A distributor's phone knows its own place (app 2.0.7): the others are
  // not shown as empty.
  final known = await ref.watch(knownPlacesProvider.future);
  return [
    for (final line in lines)
      if (known.any((place) => place.id == line.place.id)) line,
  ];
});

final _movesProvider =
    FutureProvider.autoDispose.family<List<PlaceMoveLine>, _PeriodKey>((
  ref,
  key,
) {
  final range = _range(key.period, ref.watch(clockProvider)());
  return ref.watch(placeReportsProvider).moves(
        from: range.from,
        to: range.to,
        locationId: key.locationId,
      );
});

/// The end of the last archived year, when it lies in the period.
final _archivedProvider =
    FutureProvider.autoDispose.family<DateTime?, PlaceReportPeriod>((
  ref,
  period,
) async {
  final range = _range(period, ref.watch(clockProvider)());
  final until = await ref.watch(placeReportsProvider).archivedUntil();
  return until != null && until.isAfter(range.from) ? until : null;
});

final _lossesProvider =
    FutureProvider.autoDispose.family<List<PlaceLossLine>, _PeriodKey>((
  ref,
  key,
) {
  final range = _range(key.period, ref.watch(clockProvider)());
  return ref.watch(placeReportsProvider).losses(
        from: range.from,
        to: range.to,
        locationId: key.locationId,
      );
});

/// THE PLACES (app 2.0.2, design §19.1): stock and value per place with
/// what is on the way; the movements of a period by type; the losses by
/// reason, person and place. The main device shows the whole shop; a
/// counter the same "as of" its last sync.
class PlaceReportScreen extends ConsumerStatefulWidget {
  const PlaceReportScreen({super.key});

  @override
  ConsumerState<PlaceReportScreen> createState() => _PlaceReportScreenState();
}

class _PlaceReportScreenState extends ConsumerState<PlaceReportScreen> {
  PlaceReportPeriod _period = PlaceReportPeriod.week;
  int? _place;

  String _periodText(AppLocalizations l10n, PlaceReportPeriod period) =>
      switch (period) {
        PlaceReportPeriod.week => l10n.locReport7,
        PlaceReportPeriod.month => l10n.locReport30,
        PlaceReportPeriod.quarter => l10n.locReport90,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final costs = ref.watch(allowsProvider(Permission.viewCostProfit));
    final money = ref.watch(baseMoneyProvider);
    final places = ref.watch(allPlacesProvider).value ?? const {};
    final choosable = ref.watch(knownPlacesProvider).value ?? const [];
    String number(int value) => formatMinor(value, decimals: 0, locale: locale);
    final field = DeviceGate.isField;
    final key = (
      period: _period,
      locationId: field ? choosable.firstOrNull?.id : _place,
    );
    final stock = ref.watch(_stockPerPlaceProvider);
    final moves = ref.watch(_movesProvider(key));
    final losses = ref.watch(_lossesProvider(key));
    final status = DeviceGate.isClient ? ref.watch(syncStatusProvider).value : null;

    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        );
    Widget section<T>(AsyncValue<List<T>> value, Widget Function(T) row) =>
        value.when(
          skipLoadingOnReload: true,
          loading: () => const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: LoadErrorView.new,
          data: (rows) => rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    l10n.locReportNothing,
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                )
              : Column(children: [for (final item in rows) row(item)]),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.locReportTitle)),
      body: ListView(
        key: const ValueKey('place-report'),
        padding: EdgeInsets.only(
          bottom: 16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (DeviceGate.isClient)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                syncLastSyncedText(
                  l10n,
                  status?.lastSyncAt,
                  now: ref.watch(clockProvider)(),
                  locale: locale,
                ),
                key: const ValueKey('place-report-as-of'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          header(l10n.locReportStock),
          section<PlaceStockLine>(
            stock,
            (line) => ListTile(
              key: ValueKey('place-report-stock-${line.place.id}'),
              dense: true,
              leading: Icon(placeIcon(line.place)),
              title: Text(placeName(l10n, line.place)),
              subtitle: Text(
                [
                  l10n.locReportProducts(
                    line.products,
                    number(line.products),
                  ),
                  if (line.belowZero > 0)
                    l10n.locReportBelowZero(
                      line.belowZero,
                      number(line.belowZero),
                    ),
                  if (costs && line.unknownCost > 0)
                    l10n.locReportNoCost(
                      line.unknownCost,
                      number(line.unknownCost),
                    ),
                ].join(' · '),
              ),
              trailing: costs ? Text(money(line.valueBaseMinor)) : null,
            ),
          ),
          header(l10n.locReportPeriod),
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final period in PlaceReportPeriod.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: ValueKey('place-report-${period.name}'),
                        label: Text(_periodText(l10n, period)),
                        selected: _period == period,
                        onSelected: (_) => setState(() => _period = period),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  if (!field)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: const ValueKey('place-report-all'),
                        label: Text(l10n.locReportAllPlaces),
                        selected: _place == null,
                        onSelected: (_) => setState(() => _place = null),
                      ),
                    ),
                  for (final place in choosable)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: ValueKey('place-report-place-${place.id}'),
                        label: Text(placeName(l10n, place)),
                        selected: key.locationId == place.id,
                        onSelected: (_) => setState(() => _place = place.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
          header(l10n.locReportMoves),
          section<PlaceMoveLine>(
            moves,
            (line) => ListTile(
              dense: true,
              title: Text(stockMovementText(l10n, line.type)),
              subtitle: Text(
                [
                  l10n.locReportLines(line.lines, number(line.lines)),
                  if (line.inThousandths > 0)
                    '+${formatQuantity(line.inThousandths, locale: locale)}',
                  if (line.outThousandths > 0)
                    '−${formatQuantity(line.outThousandths, locale: locale)}',
                ].join(' · '),
              ),
              trailing: costs ? Text(money(line.valueBaseMinor)) : null,
            ),
          ),
          if (ref.watch(_archivedProvider(key.period)).value
              case final DateTime until)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                l10n.repMovesArchived(formatDay(until.toLocal(), locale)),
                key: const ValueKey('place-report-archived'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          header(l10n.locReportLosses),
          section<PlaceLossLine>(
            losses,
            (line) => ListTile(
              dense: true,
              title: Text(
                line.isCount
                    ? l10n.locReportCountDifference
                    : writeOffReasonText(l10n, line.reason),
              ),
              subtitle: Text(
                [
                  placeNameOf(l10n, places, line.locationId),
                  if ((line.userName ?? '').isNotEmpty) line.userName!,
                  l10n.locReportLines(line.lines, number(line.lines)),
                ].join(' · '),
              ),
              trailing: costs
                  ? Text(
                      money(line.valueBaseMinor),
                      style: line.valueBaseMinor < 0
                          ? TextStyle(color: theme.colorScheme.error)
                          : null,
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
