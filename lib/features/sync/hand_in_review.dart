import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/sync/hand_in.dart';
import '../../data/sync/review_list.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../purchases/purchase_providers.dart' show AnyMoney;
import '../purchases/purchase_text.dart';
import '../stock/stock_text.dart';
import 'review_list_screen.dart';
import 'sync_providers.dart';

/// A REMOVED DEVICE HANDED IN, ON THE OWNER'S SCREENS (app 1.4.3; the
/// engine is `lib/data/sync/hand_in.dart`).
///
/// - [handInReviewText]: the words of a handed-in document on the review
///   list ("Invoice B-17 · 30,000 · Ali — received from a removed device"),
///   and of a catalog change of such a device that was not applied.
/// - [HandInGroups]: "OK for all of «Counter 2»" above the list — one tap
///   for a whole backlog ([HandInReview.keepAll], one transaction).
/// - [FrozenCodesDialog]: the question about the cards frozen with a
///   removed device. "Keep frozen" comes first and is chosen; the risk of a
///   double sale is said plainly before the PIN — or, once the device has
///   handed in everything, that it can no longer sell them.
/// - [handInAuditTitle] / [handInAuditFacts]: the audit log's words for
///   `SYNC_HANDED_IN`, `DEVICE_HAND_IN` and a removal with work not sent.

String _money(
  Object? minor,
  String baseCode,
  List<Currency> currencies,
  String locale,
) {
  if (minor is! int) return '';
  Currency? currency;
  for (final known in currencies) {
    if (known.code == baseCode) currency = known;
  }
  return formatMinor(
    minor.abs(),
    decimals: currency?.decimalPlaces ?? 0,
    locale: locale,
    symbol: currency == null
        ? ''
        : (currency.symbol.isEmpty ? currency.code : currency.symbol),
  );
}

/// The number of the paper stored under [key], as a person reads it ('' when
/// the line has none).
String _paper(AuditEntry line, String key, String locale) {
  final stored = line.details[key];
  if (stored is! int) return '';
  return ltrIsolate(
    documentNumber(
      formatMinor(seriesNumberOf(stored), decimals: 0, locale: locale),
      line.documentPrefix(key),
    ),
  );
}

/// The words of [line] when it is about a removed device's hand-in: a
/// handed-in document, or a change to the catalog it made that was not
/// applied. Null for every other line.
ReviewText? handInReviewText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final details = line.details;
  final action = AuditAction.fromDb(line.action);
  if (action == AuditAction.syncConflict && details['handin'] == 1) {
    final label = '${details['label'] ?? line.productName ?? ''}'.trim();
    return ReviewText(
      title: l10n.handinConflictTitle(
        label.isEmpty ? l10n.reviewNameless : label,
      ),
      body: l10n.handinConflictText(
        reviewLostText(
          l10n,
          line,
          locale: locale,
          currencies: currencies,
          baseCode: baseCode,
        ),
      ),
      restore: ReviewList.canRestore(line) ? l10n.handinConflictRestore : null,
    );
  }
  if (action != AuditAction.syncHandedIn) return null;
  final label = details['label'] is String ? details['label'] as String : '';
  final title = switch (details['kind']) {
    'sale' => l10n.handinReviewSale(_paper(line, 'invoice_no', locale)),
    'void' => l10n.handinReviewVoid(_paper(line, 'invoice_no', locale)),
    'card' => l10n.handinReviewCards(_paper(line, 'invoice_no', locale)),
    'return' => l10n.handinReviewReturn(_paper(line, 'return_no', locale)),
    'payment' => l10n.handinReviewPayment(_paper(line, 'receipt_no', locale)),
    'debt' => details['reversal'] == 1
        ? l10n.handinReviewReversal
        : l10n.handinReviewDebt,
    'expense' => switch (details['op']) {
        'edit' => l10n.handinReviewExpenseEdited(label),
        'delete' => l10n.handinReviewExpenseDeleted(label),
        _ => l10n.handinReviewExpense(label),
      },
    'shift' => l10n.handinReviewShift(_paper(line, 'shift_no', locale)),
    'stock' => stockHandInTitle(l10n, line, locale: locale),
    'transfer' || 'transfer_receipt' || 'stocktake' =>
      placeHandInTitle(l10n, line, locale: locale)!,
    _ => purchaseHandInTitle(
            l10n,
            line,
            AnyMoney.of(currencies, locale: locale),
          ) ??
          l10n.handinReviewOther,
  };
  final cards = details['cards'];
  final facts = [
    if (details['amount'] is int)
      _money(details['amount'], baseCode, currencies, locale),
    if (details['customer'] is String &&
        (details['customer'] as String).trim().isNotEmpty)
      (details['customer'] as String).trim(),
    if (cards is int && details['kind'] != 'card')
      l10n.cardsCount(
        cards,
        formatMinor(cards, decimals: 0, locale: locale),
      ),
    if (details['voided'] == 1) l10n.handinFactVoided,
    if (details['open'] == 1) l10n.handinFactOpen,
    if (details['changed'] == 1) l10n.handinFactChanged,
    if (details['gone'] == 1) l10n.handinFactGone,
  ].where((fact) => fact.isNotEmpty);
  return ReviewText(
    title: title,
    body: [
      if (facts.isNotEmpty) facts.join(' · '),
      // A change to a document deleted here: it did not come back.
      details['gone'] == 1 ? l10n.handinReviewGoneBody : l10n.handinReviewBody,
    ].join('\n'),
  );
}

/// "OK FOR ALL OF «DEVICE»": one card per removed device whose handed-in
/// documents wait on the list (two or more), above the list. No height
/// when there are none.
class HandInGroups extends ConsumerStatefulWidget {
  const HandInGroups({super.key, required this.lines});

  /// The lines the list shows.
  final List<AuditEntry> lines;

  @override
  ConsumerState<HandInGroups> createState() => _HandInGroupsState();
}

class _HandInGroupsState extends ConsumerState<HandInGroups> {
  bool _busy = false;

  Future<void> _keepAll(int device) async {
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final db = ref.read(databaseProvider).db;
    setState(() => _busy = true);
    try {
      final count = await runSave<int>(
        context,
        () => HandInReview(db).keepAll(device),
        what: 'hand-in review',
      );
      if (count == null) return;
      refreshReview(container);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.handinOkAllSnack(count))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = <int, ({int count, String name})>{};
    for (final line in widget.lines) {
      if (line.action != AuditAction.syncHandedIn.db) continue;
      final device = line.details['device'];
      if (device is! int) continue;
      final said = line.details['device_name'];
      final known = groups[device];
      groups[device] = (
        count: (known?.count ?? 0) + 1,
        name: known?.name ?? (said is String && said.isNotEmpty ? said : '$device'),
      );
    }
    groups.removeWhere((_, group) => group.count < 2);
    if (groups.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: device, value: group) in groups.entries)
          Card(
            key: ValueKey('handin-group-$device'),
            margin: const EdgeInsets.symmetric(vertical: 4),
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.handinGroupText(group.count, group.name),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton.tonal(
                      key: ValueKey('handin-ok-all-$device'),
                      onPressed: _busy ? null : () => _keepAll(device),
                      child: Text(
                        l10n.handinOkAll(group.name),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// THE CARDS FROZEN WITH A REMOVED DEVICE: keep them frozen, or release
/// them to this device. "Keep frozen" is FIRST and CHOSEN; before anyone
/// reaches the PIN the dialog says plainly what releasing risks — or, for a
/// device that handed in everything ([retired]), that it can no longer
/// sell them. Pops true for "release", false for "keep"; null when it is
/// dismissed.
class FrozenCodesDialog extends StatefulWidget {
  const FrozenCodesDialog({
    super.key,
    required this.deviceName,
    required this.count,
    required this.retired,
  });

  final String deviceName;

  /// How many unsold cards are frozen with it.
  final int count;

  /// It handed in everything and is refused for good.
  final bool retired;

  @override
  State<FrozenCodesDialog> createState() => _FrozenCodesDialogState();
}

class _FrozenCodesDialogState extends State<FrozenCodesDialog> {
  /// What is chosen: release (true) or keep (false — the default).
  bool _release = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = widget.deviceName.trim().isEmpty
        ? l10n.reviewNameless
        : widget.deviceName.trim();
    return AlertDialog(
      icon: Icon(
        widget.retired ? Icons.ac_unit : Icons.warning_amber_rounded,
        color: widget.retired ? scheme.primary : scheme.error,
      ),
      title: Text(l10n.reviewFrozenTitle(name)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.handinFrozenCount(widget.count),
            key: const ValueKey('lease-frozen-count'),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          // THE RISK, plainly, before the PIN — or why there is none.
          Text(
            widget.retired
                ? l10n.handinFrozenRetired(name)
                : l10n.handinFrozenRisk(widget.count, name),
            key: const ValueKey('lease-frozen-risk'),
            style: widget.retired
                ? null
                : theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                    fontWeight: FontWeight.w600,
                  ),
          ),
          const SizedBox(height: 8),
          RadioGroup<bool>(
            groupValue: _release,
            onChanged: (value) {
              if (value != null) setState(() => _release = value);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<bool>(
                  key: const ValueKey('lease-frozen-keep'),
                  value: false,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.leaseKeepFrozen),
                  subtitle: Text(l10n.handinFrozenKeepHint),
                ),
                RadioListTile<bool>(
                  key: const ValueKey('lease-frozen-release'),
                  value: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.leaseRelease),
                  subtitle: Text(l10n.handinFrozenReleaseHint),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const ValueKey('lease-frozen-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('lease-frozen-yes'),
          style: _release
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(_release),
          child: Text(_release ? l10n.leaseRelease : l10n.leaseKeepFrozen),
        ),
      ],
    );
  }
}

/// The title of an audit line about a hand-in where it differs from the
/// action's own: a REMOVAL with work not sent yet (app 1.4.3) is no loss —
/// it comes in when the device connects again. Null = the action's title.
String? handInAuditTitle(AppLocalizations l10n, AuditEntry entry) =>
    entry.action == AuditAction.deviceUnsentLost.db &&
            entry.details['handin'] == 1
        ? l10n.handinAuditUnsent
        : null;

/// The small facts of the audit lines of a hand-in (the generic ones —
/// device, customer, amount, numbers — are said by the log itself).
List<String> handInAuditFacts(
  AppLocalizations l10n,
  AuditEntry entry, {
  required String locale,
}) {
  final details = entry.details;
  String number(int value) => formatMinor(value, decimals: 0, locale: locale);
  int? count(String key) => details[key] is int ? details[key] as int : null;
  switch (AuditAction.fromDb(entry.action)) {
    case AuditAction.syncHandedIn:
      final cards = count('cards');
      return [
        if (details['kind'] == 'shift' && details['shift_no'] is int)
          l10n.handinReviewShift(_paper(entry, 'shift_no', locale)),
        if (cards != null) l10n.cardsCount(cards, number(cards)),
        if (details['voided'] == 1) l10n.handinFactVoided,
        if (details['open'] == 1) l10n.handinFactOpen,
        if (details['changed'] == 1) l10n.handinFactChanged,
        if (details['gone'] == 1) l10n.handinFactGone,
      ];
    case AuditAction.deviceHandIn:
      final documents = count('documents');
      final rows = count('rows');
      final dropped = count('dropped');
      return [
        if (details['name'] is String) details['name'] as String,
        if (documents != null) l10n.handinAuditDocuments(documents),
        if (rows != null) l10n.handinAuditRecords(rows),
        if (dropped != null) l10n.handinAuditNotPlaced(dropped),
        if (details['unfinished'] == 1) l10n.handinAuditUnfinished,
      ];
    case AuditAction.deviceUnsentLost:
      // Records, not cards (the log's own "count" says cards).
      final records = count('count');
      return [if (records != null) l10n.handinAuditRecords(records)];
    default:
      return const [];
  }
}
