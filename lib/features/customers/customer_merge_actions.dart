import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/customer_merge_repository.dart';
import '../../data/sync/review_list.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/pin_dialogs.dart';
import '../sync/sync_dialogs.dart';
import '../sync/sync_providers.dart';
import '../sync/sync_refresh.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'customers_providers.dart';

/// TWO CUSTOMERS THAT ARE ONE (app 1.4.3, `CustomerMergeRepository`) — the
/// screens' side of it:
/// - [mergeCustomerTwins]: the owner's answer "They are one — merge" on the
///   review list. One tap; then the PIN (in a shop with users: "manage
///   customers", or a manager's PIN) — no second question, because the
///   merge can be taken back;
/// - [CustomerMergeNotice] on a customer's page, for as long as the main
///   device remembers the merge: on the merged customer "merged into …",
///   on the kept one a line per customer that was merged into it — each
///   with "Undo merge" ([undoCustomerMerge], asked once, same PIN).
/// Nothing of this is on a client of a shop: it holds no record of a merge.
final customerMergeRepositoryProvider = Provider<CustomerMergeRepository>(
  (ref) => CustomerMergeRepository(
    ref.watch(databaseProvider).db,
    // A merge writes ledger entries: it needs the license like they do.
    guard: ref.watch(sellingGuardProvider),
  ),
);

/// What the page of a customer says about merges. Read again whenever the
/// customer is ([refreshCustomerData]).
final customerMergeInfoProvider = FutureProvider.autoDispose
    .family<CustomerMergeInfo, int>((ref, customerId) async {
  await ref.watch(customerProvider(customerId).future);
  return ref.watch(customerMergeRepositoryProvider).infoOf(customerId);
});

/// The PIN / permission in front of a merge and of its undo. Null = not
/// allowed; otherwise who allowed it (a manager for a user who may not).
Future<({String? approvedBy})?> _allowed(
  BuildContext context,
  AppLocalizations l10n,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(
      context,
      Permission.manageCustomers,
      detail: l10n.custMergePinReason,
    );
    return approval == null ? null : (approvedBy: approval.approvedByName);
  }
  if (!await requirePinIfSet(context, reason: l10n.custMergePinReason)) {
    return null;
  }
  return (approvedBy: null);
}

void _refresh(ProviderContainer container) {
  // Customers, their accounts, invoices, the ledger, special prices.
  SyncRefresher.now(container, const {
    'audit_log',
    'customers',
    'debt_transactions',
    'customer_prices',
  });
  refreshCustomerData(container);
  container.invalidate(customerMergeInfoProvider);
  refreshReview(container);
}

/// THE OWNER'S ANSWER "They are one — merge" to [line] of the review list:
/// the newcomer is merged into the customer that was here.
Future<void> mergeCustomerTwins(BuildContext context, AuditEntry line) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final allowed = await _allowed(context, l10n);
  if (allowed == null || !context.mounted) return;
  String name(Object? value) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? l10n.reviewNameless : text;
  }

  final merged = name(line.details['customer']);
  final kept = name(line.details['other_name']);
  final db = container.read(databaseProvider).db;
  final guard = container.read(sellingGuardProvider);
  final result = await runSave<ReviewRestore>(
    context,
    () async {
      await guard.ensureCanRecordDebt();
      return ReviewList(db).restore(
        line,
        approvedBy: allowed.approvedBy,
        // What the two ledger entries say when a balance moves.
        mergeNotes: (
          merged: l10n.custMergeNoteInto(kept),
          kept: l10n.custMergeNoteFrom(merged),
        ),
      );
    },
    what: 'merge customers',
  );
  if (result == null) return;
  _refresh(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          ReviewRestore.done => l10n.custMergedSnack(kept),
          ReviewRestore.gone => l10n.reviewGoneSnack,
          ReviewRestore.refused ||
          ReviewRestore.notPossible =>
            l10n.reviewRefusedSnack,
        }),
      ),
    );
}

/// Takes the merge of [mergedId] («[mergedName]») into «[keptName]» back:
/// one question that says what comes back and what does not, then the PIN.
Future<void> undoCustomerMerge(
  BuildContext context, {
  required int mergedId,
  required String mergedName,
  required String keptName,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('cust-undo-merge-dialog'),
      icon: Icons.call_split,
      title: l10n.custUndoMergeTitle,
      message: l10n.custUndoMergeText(mergedName, keptName),
      confirm: l10n.custUndoMerge,
    ),
  );
  if (yes != true || !context.mounted) return;
  final allowed = await _allowed(context, l10n);
  if (allowed == null || !context.mounted) return;
  final merges = container.read(customerMergeRepositoryProvider);
  CustomerMergeRefusal? refused;
  final done = await runSave<bool>(
    context,
    () async {
      try {
        await merges.undo(
          mergedId,
          approvedBy: allowed.approvedBy,
          note: l10n.custMergeNoteUndo,
        );
        return true;
      } on CustomerMergeException catch (refusal) {
        refused = refusal.reason;
        return false;
      }
    },
    what: 'undo customer merge',
  );
  if (done == null) return;
  _refresh(container);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          done
              ? l10n.custUndoneSnack
              : refused == CustomerMergeRefusal.keptIsMerged
                  ? l10n.custUndoBlocked(keptName)
                  : l10n.custUndoNothing,
        ),
      ),
    );
}

/// On a customer's page: what was merged, with "Undo merge". No height at
/// all for a customer no merge is remembered of (and on every client).
class CustomerMergeNotice extends ConsumerWidget {
  const CustomerMergeNotice({
    super.key,
    required this.customerId,
    required this.customerName,
  });

  final int customerId;
  final String customerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(customerMergeInfoProvider(customerId)).value;
    if (info == null || info.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(
      key: const ValueKey('cust-merge-notice'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (info.mergedInto case final into?)
          MergeNoticeRow(
            text: l10n.custMergedIntoBanner(into.name),
            undoKey: ValueKey(
              into.undoable ? 'cust-undo-merge' : 'cust-undo-merge-later',
            ),
            undo: !into.undoable
                ? null
                : () => undoCustomerMerge(
                    context,
                    mergedId: customerId,
                    mergedName: customerName,
                    keptName: into.name,
                  ),
          ),
        for (final one in info.absorbed)
          MergeNoticeRow(
            text: l10n.custAbsorbedLine(one.name),
            undoKey: ValueKey(
              one.undoable
                  ? 'cust-undo-merge-${one.id}'
                  : 'cust-undo-merge-later-${one.id}',
            ),
            undo: !one.undoable
                ? null
                : () => undoCustomerMerge(
                    context,
                    mergedId: one.id,
                    mergedName: one.name,
                    keptName: customerName,
                  ),
          ),
      ],
    );
  }
}

/// One merge on the page of a customer or a supplier: what was merged, and
/// "Undo merge" — or, where [undo] is null, that it is undone once the
/// former main device has connected.
class MergeNoticeRow extends StatelessWidget {
  const MergeNoticeRow({
    super.key,
    required this.text,
    required this.undoKey,
    required this.undo,
  });

  final String text;
  final Key undoKey;
  final VoidCallback? undo;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(top: 2, end: 8),
                child: Icon(
                  Icons.call_merge,
                  size: 20,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          if (undo != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: undoKey,
                onPressed: undo,
                child: Text(l10n.custUndoMerge),
              ),
            )
          else
            // Known here from the audit log only (this device became
            // main without a hand-over): no exact undo record yet.
            Padding(
              key: undoKey,
              padding: const EdgeInsetsDirectional.fromSTEB(28, 4, 8, 6),
              child: Text(
                l10n.custUndoAfterHandOver,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
