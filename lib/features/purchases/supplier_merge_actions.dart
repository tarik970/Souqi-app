import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/widgets/hub_only_notice.dart';
import '../../core/widgets/save_guard.dart';
import '../../data/repositories/supplier_merge_repository.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../customers/customer_merge_actions.dart' show MergeNoticeRow;
import '../security/pin_dialogs.dart';
import '../sync/sync_dialogs.dart';
import '../users/authorize.dart';
import '../users/user_session.dart';
import 'purchase_providers.dart';
import 'suppliers_screen.dart';

/// TWO SUPPLIERS THAT ARE ONE (app 2.0.5, `SupplierMergeRepository`) — the
/// screens' side: "Merge with another supplier" in the menu of an account,
/// the owner's answer "It is one" on the review list ([supplierMergeNotes]),
/// and [SupplierMergeNotice] with "Undo merge" on both accounts. On the main
/// device only.
final supplierMergeRepositoryProvider = Provider<SupplierMergeRepository>(
  (ref) => SupplierMergeRepository(
    ref.watch(databaseProvider).db,
    guard: ref.watch(sellingGuardProvider),
  ),
);

final supplierMergeInfoProvider = FutureProvider.autoDispose
    .family<SupplierMergeInfo, int>((ref, supplierId) async {
  await ref.watch(supplierProvider(supplierId).future);
  return ref.watch(supplierMergeRepositoryProvider).infoOf(supplierId);
});

/// What the entries of the two accounts say about a merge.
({String merged, String kept}) supplierMergeNotes(
  AppLocalizations l10n, {
  required String merged,
  required String kept,
}) =>
    (
      merged: l10n.custMergeNoteInto(kept),
      kept: l10n.custMergeNoteFrom(merged),
    );

/// [supplierMergeNotes] for the review list's [line].
({String merged, String kept}) supplierMergeNotesOf(
  AppLocalizations l10n,
  AuditEntry line,
) {
  String name(Object? value) {
    final text = value is String ? value.trim() : '';
    return text.isEmpty ? l10n.reviewNameless : text;
  }

  return supplierMergeNotes(
    l10n,
    merged: name(line.details['supplier']),
    kept: name(line.details['other_name']),
  );
}

/// The PIN (a shop without users) or the permission. Null = not allowed.
Future<({String? approvedBy})?> _allowed(
  BuildContext context,
  AppLocalizations l10n,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (container.read(multiUserProvider)) {
    final approval = await authorizeBy(
      context,
      Permission.manageSuppliers,
      detail: l10n.purMergePinReason,
    );
    return approval == null ? null : (approvedBy: approval.approvedByName);
  }
  if (!await requirePinIfSet(context, reason: l10n.purMergePinReason)) {
    return null;
  }
  return (approvedBy: null);
}

String _refusalText(
  AppLocalizations l10n,
  SupplierMergeRefusal refusal,
  String keptName,
) =>
    switch (refusal) {
      SupplierMergeRefusal.keptIsMerged => l10n.purUndoBlocked(keptName),
      SupplierMergeRefusal.notHere => l10n.custUndoAfterHandOver,
      SupplierMergeRefusal.notMerged => l10n.custUndoNothing,
      _ => l10n.reviewRefusedSnack,
    };

void _say(ScaffoldMessengerState? messenger, String text) => messenger
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// "MERGE WITH ANOTHER SUPPLIER": who [supplier] is really, one question
/// that says what moves, then the PIN. Returns the supplier that was kept.
Future<Supplier?> mergeSupplier(BuildContext context, Supplier supplier) async {
  if (refusedOnClient(context)) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final kept = await Navigator.of(context).push(
    MaterialPageRoute<Supplier>(
      builder: (_) => SuppliersScreen(pick: true, mergeOf: supplier.id),
    ),
  );
  if (kept == null || !context.mounted) return null;
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => SyncConfirmDialog(
      key: const ValueKey('supplier-merge-dialog'),
      icon: Icons.call_merge,
      title: l10n.purMergeTitle(supplier.name, kept.name),
      message: l10n.purMergeText(supplier.name, kept.name),
      confirm: l10n.purMergeDo,
    ),
  );
  if (yes != true || !context.mounted) return null;
  final allowed = await _allowed(context, l10n);
  if (allowed == null || !context.mounted) return null;
  final notes =
      supplierMergeNotes(l10n, merged: supplier.name, kept: kept.name);
  SupplierMergeRefusal? refused;
  final done = await runSave<bool>(
    context,
    () async {
      try {
        await container.read(supplierMergeRepositoryProvider).merge(
              keepId: kept.id,
              mergeId: supplier.id,
              approvedBy: allowed.approvedBy,
              noteMerged: notes.merged,
              noteKept: notes.kept,
            );
        return true;
      } on SupplierMergeException catch (refusal) {
        refused = refusal.reason;
        return false;
      }
    },
    what: 'merge suppliers',
  );
  refreshAfterPurchase(container);
  if (done == null) return null;
  _say(
    messenger,
    done
        ? l10n.purMergedSnack(kept.name)
        : _refusalText(l10n, refused!, kept.name),
  );
  return done ? kept : null;
}

/// Takes the merge of [merged] into [keptName] back.
Future<void> undoSupplierMerge(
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
      key: const ValueKey('supplier-undo-merge-dialog'),
      icon: Icons.call_split,
      title: l10n.custUndoMergeTitle,
      message: l10n.purUndoMergeText(mergedName, keptName),
      confirm: l10n.custUndoMerge,
    ),
  );
  if (yes != true || !context.mounted) return;
  final allowed = await _allowed(context, l10n);
  if (allowed == null || !context.mounted) return;
  SupplierMergeRefusal? refused;
  final done = await runSave<bool>(
    context,
    () async {
      try {
        await container.read(supplierMergeRepositoryProvider).undo(
              mergedId,
              approvedBy: allowed.approvedBy,
              note: l10n.custMergeNoteUndo,
            );
        return true;
      } on SupplierMergeException catch (refusal) {
        refused = refusal.reason;
        return false;
      }
    },
    what: 'undo supplier merge',
  );
  refreshAfterPurchase(container);
  if (done == null) return;
  _say(
    messenger,
    done ? l10n.custUndoneSnack : _refusalText(l10n, refused!, keptName),
  );
}

/// On a supplier's page: what was merged, with "Undo merge". No height where
/// no merge is remembered (and on every client).
class SupplierMergeNotice extends ConsumerWidget {
  const SupplierMergeNotice({super.key, required this.supplier});

  final Supplier supplier;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(supplierMergeInfoProvider(supplier.id)).value;
    if (info == null || info.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(
      key: const ValueKey('supplier-merge-notice'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (info.mergedInto case final into?)
          MergeNoticeRow(
            text: l10n.purMergedIntoBanner(into.name),
            undoKey: const ValueKey('supplier-undo-merge'),
            undo: !into.undoable
                ? null
                : () => undoSupplierMerge(
                      context,
                      mergedId: supplier.id,
                      mergedName: supplier.name,
                      keptName: into.name,
                    ),
          ),
        for (final one in info.absorbed)
          MergeNoticeRow(
            text: l10n.purAbsorbedLine(one.name),
            undoKey: ValueKey('supplier-undo-merge-${one.id}'),
            undo: !one.undoable
                ? null
                : () => undoSupplierMerge(
                      context,
                      mergedId: one.id,
                      mergedName: one.name,
                      keptName: supplier.name,
                    ),
          ),
      ],
    );
  }
}
