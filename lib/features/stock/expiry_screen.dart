import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/reports/xlsx_writer.dart';
import '../../core/utils/shop_clock.dart';
import '../../core/widgets/save_guard.dart';
import '../../domain/models/expiry.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/stock.dart';
import '../../l10n/generated/app_localizations.dart';
import '../debts/debt_providers.dart' show baseMoneyProvider;
import '../debts/debt_widgets.dart' show formatDay;
import '../security/audit_providers.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'location_providers.dart';
import 'stock_dialogs.dart';
import 'stock_providers.dart';
import 'stock_report_kit.dart';
import 'stock_text.dart';

/// Opens "Expires soon" — behind `viewStock`.
Future<void> openExpiry(BuildContext context) async {
  final navigator = Navigator.of(context);
  if (!await authorize(context, Permission.viewStock, opensAScreen: true)) {
    return;
  }
  if (!navigator.mounted) return;
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => const ExpiryScreen()),
  );
}

/// What expires within so many days (null = everything with a date); what
/// has expired is always among it.
final expiringProvider =
    FutureProvider.autoDispose.family<List<ExpiringLine>, int?>((ref, days) {
  final now = ShopClock.now().toLocal();
  return ref.watch(stockReportsProvider).expiring(
        until: days == null
            ? null
            : DateTime(now.year, now.month, now.day + days + 1)
                .subtract(const Duration(milliseconds: 1)),
      );
});

/// EXPIRES SOON (app 2.0.6, docs/inventory-design.md §11.3): product, date,
/// how many are PROBABLY left — the oldest goods are taken to be sold first
/// — and what they are worth. A tap writes them off: the dialog opens with
/// that quantity, and the person corrects it.
class ExpiryScreen extends ConsumerStatefulWidget {
  const ExpiryScreen({super.key});

  @override
  ConsumerState<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends ConsumerState<ExpiryScreen> {
  int? _days = 30;
  bool _busy = false;

  Future<void> _writeOff(ExpiringLine line, String unit) async {
    if (_busy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final l10n = AppLocalizations.of(context);
    final locale = ref.read(appLocaleProvider).languageCode;
    final approval = await authorizeBy(
      context,
      Permission.adjustStock,
      detail: line.name,
    );
    if (approval == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final stock = container.read(stockRepositoryProvider);
      final here = await container.read(stockPlaceProvider.future);
      // Where some are, the most first; the estimate knows no place.
      final places = <({int id, String name, String have, int qty})>[];
      for (final place in await stock.locations()) {
        if (place.isTransit || !place.isActive) continue;
        final there = (await stock.stockOf(
          [line.productId],
          locationId: place.id,
        ))[line.productId];
        if (there == null || !there.isCounted || there.qtyThousandths <= 0) {
          continue;
        }
        places.add(
          (
            id: place.id,
            name: placeName(l10n, place),
            have: stockQty(there.qtyThousandths, unit, locale: locale),
            qty: there.qtyThousandths,
          ),
        );
      }
      places.sort((a, b) => b.qty.compareTo(a.qty));
      if (!mounted) return;
      final choice = await showDialog<WriteOffChoice>(
        context: context,
        builder: (_) => WriteOffDialog(
          name: line.name,
          unitName: unit,
          qtyThousandths: line.qtyThousandths,
          reason: WriteOffReason.expired,
          places: [
            for (final place in places)
              (id: place.id, name: place.name, have: place.have),
          ],
        ),
      );
      final from = choice?.locationId ?? here?.id;
      if (choice == null || from == null || !mounted) return;
      await runSave<bool>(
        context,
        what: 'write off',
        () async {
          await stock.writeOff(
            productId: line.productId,
            locationId: from,
            qtyThousandths: choice.qtyThousandths,
            reason: choice.reason,
            note: choice.note,
            approvedBy: approval.approvedByName,
          );
          return true;
        },
      );
      refreshStockData(container);
      container.invalidate(auditLogProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final costs = ref.watch(allowsProvider(Permission.viewCostProfit));
    final money = ref.watch(baseMoneyProvider);
    final now = ShopClock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    String unit(ExpiringLine line) =>
        reportUnit(line.unitAr, line.unitEn, locale);

    return ReportPage<List<ExpiringLine>>(
      title: l10n.expTitle,
      hint: l10n.expHint,
      empty: l10n.expNone,
      value: ref.watch(expiringProvider(_days)),
      isEmpty: (lines) => lines.isEmpty,
      controls: [
        ReportChips<int?>(
          choices: [
            for (final days in const [7, 30, 90]) (days, l10n.daysCount(days)),
            (null, l10n.filterAll),
          ],
          selected: _days,
          nameOf: (days) => 'expiry-${days ?? 'all'}',
          onSelected: (days) => setState(() => _days = days),
        ),
      ],
      lines: (lines) => (
        lines.length,
        (index) {
          final line = lines[index];
          final day = line.expiresAt.toLocal();
          final gone = day.isBefore(today);
          return ListTile(
            key: ValueKey('expiry-${line.productId}-$index'),
            title: Text(line.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  gone
                      ? l10n.expWas(formatDay(day, locale))
                      : l10n.purExpiresOn(formatDay(day, locale)),
                  style:
                      gone ? TextStyle(color: theme.colorScheme.error) : null,
                ),
                Text(
                  [
                    l10n.expProbably(
                      stockQty(line.qtyThousandths, unit(line), locale: locale),
                    ),
                    if (costs)
                      if (line.valueBaseMinor case final value?)
                        l10n.expWorth(money(value)),
                  ].join(' · '),
                ),
              ],
            ),
            trailing: IconButton(
              key: ValueKey('expiry-write-off-$index'),
              tooltip: l10n.stkWriteOff,
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _busy ? null : () => _writeOff(line, unit(line)),
            ),
            onTap: _busy ? null : () => _writeOff(line, unit(line)),
          );
        },
      ),
      table: (lines) => ReportTable(
        title: l10n.expTitle,
        fileName: 'expiry',
        about: _days == null ? l10n.filterAll : l10n.daysCount(_days!),
        columns: [
          l10n.repColProduct,
          l10n.repColExpires,
          l10n.repColQty,
          l10n.repColUnit,
          if (costs) l10n.repColValue,
        ],
        rows: [
          for (final line in lines)
            [
              XlsxText(line.name),
              XlsxDate(line.expiresAt.toLocal()),
              XlsxNumber(line.qtyThousandths, decimals: 3),
              XlsxText(unit(line)),
              if (costs)
                line.valueBaseMinor == null
                    ? null
                    : XlsxMoney(line.valueBaseMinor!, decimals: money.decimals),
            ],
        ],
      ),
    );
  }
}
