import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/document_number.dart';
import '../../core/format/region_format.dart';
import '../../core/money/money_format.dart';
import '../../core/providers.dart';
import '../../core/utils/bidi.dart';
import '../../core/widgets/load_error_view.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/sync/code_leases.dart';
import '../../data/sync/review_list.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import '../vouchers/voucher_providers.dart';
import 'sync_dialogs.dart';
import 'sync_providers.dart';
import 'sync_refresh.dart';

/// THE OWNER'S REVIEW LIST (app 1.4.2; `ReviewList`): what the merge of the
/// devices' work decided on its own. One card per decision — what
/// happened, which device, when — and one tap to leave it as it is or to
/// put back what lost. On the main device only.
///
/// - [HomeReviewCard]: the line on the home screen with the count; no
///   height at all while nothing waits and on every other device.
/// - [ReviewListScreen]: the list.
/// - [decideFrozenCodes]: the one decision that needs the owner's PIN — the
///   card codes frozen with a removed device — shared with the card stock
///   screen.

/// What a card of the list says.
class ReviewText {
  const ReviewText({
    required this.title,
    required this.body,
    this.restore,
    this.keep,
  });

  final String title;
  final String body;

  /// The label of "put back"; null = there is nothing to put back.
  final String? restore;

  /// The label of "leave it"; null = the ordinary one.
  final String? keep;
}

String _money(
  Object? minor,
  Object? currencyCode,
  List<Currency> currencies,
  String locale,
) {
  if (minor is! int) return '';
  Currency? currency;
  for (final known in currencies) {
    if (known.code == currencyCode) currency = known;
  }
  return formatMinor(
    minor,
    decimals: currency?.decimalPlaces ?? 0,
    locale: locale,
    symbol: currency == null
        ? ''
        : (currency.symbol.isEmpty ? currency.code : currency.symbol),
  );
}

String _quoted(Object? value) {
  final text = '$value'.trim();
  return '«${text.length > 40 ? '${text.substring(0, 40)}…' : text}»';
}

/// The values that lost, as a person reads them: "Price 1,500, Name «X»".
/// Columns nobody knows by name are one "other details" at the end.
String reviewLostText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final lost = line.details['lost'];
  if (lost is! Map) return '';
  final parts = <String>[];
  var other = false;
  for (final MapEntry(:key, :value) in lost.entries) {
    switch ('$key') {
      case 'name':
        parts.add('${l10n.reviewFieldName} ${_quoted(value)}');
      case 'price_minor':
        parts.add(
          '${l10n.reviewFieldPrice} '
          '${_money(value, line.details['price_currency'], currencies, locale)}'
              .trim(),
        );
      case 'cost_minor':
        parts.add(
          '${l10n.reviewFieldCost} '
          '${_money(value, line.details['cost_currency'], currencies, locale)}'
              .trim(),
        );
      case 'credit_limit_base_minor':
        parts.add(
          '${l10n.reviewFieldLimit} '
          '${_money(value, baseCode, currencies, locale)}'
              .trim(),
        );
      case 'barcode':
        parts.add('${l10n.reviewFieldBarcode} ${ltrIsolate('$value')}');
      case 'code':
        parts.add('${l10n.reviewFieldCode} ${ltrIsolate('$value')}');
      case 'phone':
        parts.add('${l10n.reviewFieldPhone} ${ltrIsolate('$value')}');
      // Kept in step with the value above them: not facts of their own.
      case 'name_norm' ||
            'phone_norm' ||
            'currency_code' ||
            'cost_currency_code':
        break;
      default:
        other = true;
    }
  }
  if (other || parts.isEmpty) parts.add(l10n.reviewFieldOther);
  return parts.join(l10n.reviewListSeparator);
}

/// The words of one line of the review list.
ReviewText reviewText(
  AppLocalizations l10n,
  AuditEntry line, {
  required String locale,
  required List<Currency> currencies,
  required String baseCode,
}) {
  final details = line.details;
  String number(int value) => formatMinor(value, decimals: 0, locale: locale);
  String name(Object? value, [String? orElse]) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? (orElse ?? l10n.reviewNameless) : text;
  }

  final label = name(details['label'] ?? line.productName);
  switch (AuditAction.fromDb(line.action)) {
    case AuditAction.syncConflict:
      return ReviewText(
        title: l10n.reviewConflictTitle(label),
        body: l10n.reviewConflictText(
          reviewLostText(
            l10n,
            line,
            locale: locale,
            currencies: currencies,
            baseCode: baseCode,
          ),
        ),
        restore: ReviewList.canRestore(line) ? l10n.reviewConflictRestore : null,
      );
    case AuditAction.syncDuplicate:
      final field = switch (details['column']) {
        'barcode' => l10n.reviewFieldBarcode,
        'code' => l10n.reviewFieldCode,
        'name' || 'name_norm' => l10n.reviewFieldName,
        _ => l10n.reviewFieldOther,
      };
      return ReviewText(
        title: l10n.reviewDuplicateTitle(label),
        body: l10n.reviewDuplicateText(
          field,
          details['value'] == null ? '' : ltrIsolate('${details['value']}'),
        ),
        restore:
            ReviewList.canRestore(line) ? l10n.reviewDuplicateRestore : null,
      );
    case AuditAction.syncOverLimit:
      return ReviewText(
        title: l10n.reviewOverLimitTitle(name(details['customer'])),
        body: l10n.reviewOverLimitText(
          _money(details['new_balance'], baseCode, currencies, locale),
          _money(details['limit'], baseCode, currencies, locale),
        ),
      );
    case AuditAction.syncProductKept:
      return ReviewText(
        title: l10n.reviewProductKeptTitle(label),
        body: l10n.reviewProductKeptText,
        restore:
            ReviewList.canRestore(line) ? l10n.reviewProductKeptRestore : null,
      );
    case AuditAction.syncSoldDeleted:
      return ReviewText(
        title: l10n.reviewSoldDeletedTitle(name(details['names'], label)),
        body: l10n.reviewSoldDeletedText,
      );
    case AuditAction.hubAbsenceExtend:
      final until = details['until'];
      final by = details['approved_by'];
      return ReviewText(
        title: l10n.reviewExtendTitle(name(details['device_name'])),
        body: [
          if (until is int)
            l10n.reviewExtendText(
              shortDateFormat(locale).format(
                DateTime.fromMillisecondsSinceEpoch(until, isUtc: true)
                    .toLocal(),
              ),
            ),
          if (by is String && by.isNotEmpty) l10n.reviewApprovedBy(by),
        ].join(' '),
      );
    case AuditAction.codeLeaseFrozen:
      final count = details['count'];
      return ReviewText(
        title: l10n.reviewFrozenTitle(name(details['device_name'])),
        body: l10n.leaseFrozenText(number(count is int ? count : 0)),
        restore: ReviewList.canRestore(line) ? l10n.leaseRelease : null,
        keep: l10n.leaseKeepFrozen,
      );
    case AuditAction.codeSoldTwice:
      String paper(String key, String? prefix) {
        final stored = details[key];
        return stored is int
            ? ltrIsolate(
                documentNumber(number(seriesNumberOf(stored)), prefix),
              )
            : '';
      }
      return ReviewText(
        title: l10n.reviewTwiceTitle(label),
        body: l10n.reviewTwiceText(
          paper('invoice_no', line.documentPrefix('invoice_no')),
          paper(
            'other_invoice_no',
            details['other_invoice_prefix'] as String?,
          ),
        ),
      );
    default:
      return ReviewText(title: label, body: '');
  }
}

/// THE OWNER DECIDES ABOUT THE CARD CODES FROZEN WITH A REMOVED DEVICE:
/// [release] them to the main device, or keep them frozen. Asked twice on
/// purpose — a plain question that says what each answer means, then the
/// PIN (in a shop with users: the Owner, or a manager's PIN) — and written
/// to the audit log with who allowed it. True when it was decided.
///
/// [line] is the review list's question about that device when it is
/// still open (it is answered with this); without one the codes alone are
/// released.
Future<bool> decideFrozenCodes(
  BuildContext context, {
  required int deviceNo,
  required String deviceName,
  required bool release,
  AuditEntry? line,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final db = container.read(databaseProvider).db;
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: ValueKey(release ? 'lease-release-dialog' : 'lease-keep-dialog'),
      title: release ? l10n.leaseReleaseTitle : l10n.leaseKeepTitle,
      message: release
          ? l10n.leaseReleaseText(deviceName)
          : l10n.leaseKeepText(deviceName),
      confirm: release ? l10n.leaseRelease : l10n.leaseKeepFrozen,
      danger: release,
    ),
  );
  if (yes != true || !context.mounted) return false;
  String? approvedBy;
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(
      context,
      null,
      detail: release ? l10n.leaseReleaseTitle : l10n.leaseKeepTitle,
    );
    if (approval == null) return false;
    approvedBy = approval.approvedByName;
  } else if (!await requirePinIfSet(context, reason: l10n.leasePinReason)) {
    return false;
  }
  if (!context.mounted) return false;
  final done = await runSave<bool>(
    context,
    () async {
      final list = ReviewList(db);
      final question = line ?? await list.frozenQuestion(deviceNo);
      if (question != null) {
        if (release) {
          await list.restore(question, approvedBy: approvedBy);
        } else {
          await list.keep(question, approvedBy: approvedBy);
        }
      } else if (release) {
        await CodeLeases(db).releaseFrozen(deviceNo, approvedBy: approvedBy);
      }
      return true;
    },
    what: 'frozen codes',
  );
  if (done != true) return false;
  refreshVoucherData(container);
  refreshReview(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(release ? l10n.leaseReleasedSnack : l10n.leaseKeptSnack),
      ),
    );
  return true;
}

/// Opens the list — behind the same door as the settings.
void openReviewList(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const ReviewListScreen()),
  );
}

/// The line on the main device's home screen: how many decisions wait.
class HomeReviewCard extends ConsumerWidget {
  const HomeReviewCard({
    super.key,
    required this.onOpen,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 0),
  });

  final VoidCallback onOpen;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(reviewCountProvider).value ?? 0;
    if (count <= 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    return Padding(
      padding: padding,
      child: Card(
        margin: EdgeInsets.zero,
        color: theme.colorScheme.secondaryContainer,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('home-review'),
          leading: Badge(
            key: const ValueKey('home-review-badge'),
            label: Text(formatMinor(count, decimals: 0, locale: locale)),
            child: Icon(
              Icons.rule,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          title: Text(l10n.reviewTitle),
          subtitle: Text(l10n.reviewHomeText),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpen,
        ),
      ),
    );
  }
}

class ReviewListScreen extends ConsumerWidget {
  const ReviewListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final items = ref.watch(reviewItemsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.reviewTitle)),
      body: items.when(
        loading: () => const SizedBox.shrink(),
        error: (e, stack) => LoadErrorView(e, stack),
        data: (lines) => lines.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    l10n.reviewEmpty,
                    key: const ValueKey('review-empty'),
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                key: const ValueKey('review-list'),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      l10n.reviewIntro,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  for (final line in lines)
                    _ReviewCard(key: ValueKey('review-item-${line.id}'), line: line),
                ],
              ),
      ),
    );
  }
}

class _ReviewCard extends ConsumerStatefulWidget {
  const _ReviewCard({super.key, required this.line});

  final AuditEntry line;

  @override
  ConsumerState<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends ConsumerState<_ReviewCard> {
  bool _busy = false;

  bool get _isFrozen =>
      AuditAction.fromDb(widget.line.action) == AuditAction.codeLeaseFrozen;

  void _say(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _frozen({required bool release}) async {
    final line = widget.line;
    final device = line.details['device'];
    if (device is! int) return;
    setState(() => _busy = true);
    try {
      await decideFrozenCodes(
        context,
        deviceNo: device,
        deviceName: (line.details['device_name'] as String?) ?? '',
        release: release,
        line: line,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _keep() async {
    if (_isFrozen) return _frozen(release: false);
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final db = ref.read(databaseProvider).db;
    setState(() => _busy = true);
    try {
      final done = await runSave<bool>(
        context,
        () async {
          await ReviewList(db).keep(widget.line);
          return true;
        },
        what: 'review keep',
      );
      if (done != true) return;
      refreshReview(container);
      if (mounted) _say(l10n.reviewKeptSnack);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    if (_isFrozen) return _frozen(release: true);
    final l10n = AppLocalizations.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final db = ref.read(databaseProvider).db;
    final table = widget.line.details['table'];
    setState(() => _busy = true);
    try {
      final result = await runSave<ReviewRestore>(
        context,
        () => ReviewList(db).restore(widget.line),
        what: 'review restore',
      );
      if (result == null) return;
      // What was put back shows at once on this device's own screens.
      SyncRefresher.now(container, {
        'audit_log',
        if (table is String) table,
        if (widget.line.productId != null) 'products',
      });
      refreshReview(container);
      if (!mounted) return;
      _say(switch (result) {
        ReviewRestore.done => l10n.reviewRestoredSnack,
        ReviewRestore.gone => l10n.reviewGoneSnack,
        ReviewRestore.refused => l10n.reviewRefusedSnack,
        ReviewRestore.notPossible => l10n.reviewRefusedSnack,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = ref.watch(appLocaleProvider).languageCode;
    final line = widget.line;
    final text = reviewText(
      l10n,
      line,
      locale: locale,
      currencies: ref.watch(currenciesProvider).value ?? const [],
      baseCode: ref.watch(baseCurrencyProvider).value?.code ?? '',
    );
    final device = line.details['device_name'];
    final small = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(text.title, style: theme.textTheme.titleMedium),
            if (text.body.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(text.body),
            ],
            const SizedBox(height: 6),
            Text(
              [
                if (device is String && device.isNotEmpty)
                  l10n.reviewDeviceLine(device),
                shortDateFormat(locale)
                    .add_jm()
                    .format(line.createdAt.toLocal()),
              ].join(' · '),
              key: ValueKey('review-when-${line.id}'),
              style: small,
            ),
            const SizedBox(height: 4),
            // A Wrap: two long labels (Arabic, a large font) go on two
            // lines instead of overflowing the card.
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                if (text.restore != null)
                  TextButton(
                    key: ValueKey('review-restore-${line.id}'),
                    onPressed: _busy ? null : _restore,
                    child: Text(text.restore!),
                  ),
                FilledButton.tonal(
                  key: ValueKey('review-keep-${line.id}'),
                  onPressed: _busy ? null : _keep,
                  child: Text(
                    text.keep ??
                        (text.restore == null
                            ? l10n.reviewSeen
                            : l10n.reviewKeep),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
