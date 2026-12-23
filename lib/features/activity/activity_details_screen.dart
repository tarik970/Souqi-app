import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/sync/sync_spec.dart';
import '../../domain/models/permission.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../archive/invoice_detail_screen.dart';
import '../customers/customer_detail_screen.dart';
import '../debts/receipt_screen.dart';
import '../expenses/expense_form_screen.dart';
import '../products/product_form_screen.dart';
import '../purchases/purchase_detail_screen.dart';
import '../purchases/purchase_paper_screens.dart';
import '../purchases/supplier_account_screen.dart';
import '../reports/list_filter_bar.dart';
import '../returns/return_screen.dart';
import '../security/audit_providers.dart';
import '../shifts/shift_detail_screen.dart';
import '../stock/stocktake_screens.dart';
import '../stock/transfer_screens.dart';
import '../users/user_session.dart';
import 'activity_text.dart';

/// What a line of the log leads to.
enum ActivityTargetKind {
  invoice,
  returnDocument,
  receipt,
  customer,
  product,
  purchase,
  purchaseReturn,
  supplier,
  supplierReceipt,
  transfer,
  stocktake,
  shift,
  expense,
}

/// The document of a line; [id] null = it was deleted here, or is in an
/// archived year.
typedef ActivityTarget = ({ActivityTargetKind kind, int? id});

/// WHAT A TAP ON "OPEN" SHOWS: the document the line is about, else its
/// customer, else its product. Null: the line is about none (a setting, a
/// sign-in), or whoever is signed in may not open it.
Future<ActivityTarget?> activityTargetOf(
  DatabaseExecutor db,
  AuditEntry entry, {
  required bool Function(ActivityTargetKind kind) may,
}) async {
  Future<Map<String, Object?>?> row(String table, int? id) async {
    if (id == null) return null;
    final rows =
        await db.query(table, where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  final kind = switch (entry.entityType) {
    'invoice' => ActivityTargetKind.invoice,
    'return' => ActivityTargetKind.returnDocument,
    'debt_entry' => ActivityTargetKind.receipt,
    'customer' => ActivityTargetKind.customer,
    'product' || 'stock' => ActivityTargetKind.product,
    'purchase' => ActivityTargetKind.purchase,
    'purchase_return' => ActivityTargetKind.purchaseReturn,
    'supplier' => ActivityTargetKind.supplier,
    'supplier_entry' => ActivityTargetKind.supplierReceipt,
    'transfer' => ActivityTargetKind.transfer,
    'stocktake' => ActivityTargetKind.stocktake,
    'shift' => ActivityTargetKind.shift,
    'expense' => ActivityTargetKind.expense,
    _ => entry.customerId != null
        ? ActivityTargetKind.customer
        : entry.productId != null
            ? ActivityTargetKind.product
            : null,
  };
  if (kind == null) return null;

  ActivityTarget? of(ActivityTargetKind kind, Object? id) =>
      may(kind) ? (kind: kind, id: id as int?) : null;

  switch (kind) {
    case ActivityTargetKind.product:
      final id =
          entry.productId ?? (entry.entityType == 'product' ? entry.entityId : null);
      return of(kind, (await row('products', id))?['id']);
    case ActivityTargetKind.customer:
      final id = entry.entityType == 'customer' ? entry.entityId : null;
      return of(
        kind,
        (await row('customers', id ?? entry.customerId))?['id'],
      );
    case ActivityTargetKind.receipt:
      final said = await row('debt_transactions', entry.entityId);
      // Only money that was taken in has a receipt; the rest is on the
      // customer's page.
      if (said?['receipt_no'] != null) return of(kind, said!['id']);
      if (said == null) return of(kind, null);
      return of(ActivityTargetKind.customer, said['customer_id']);
    case ActivityTargetKind.supplierReceipt:
      final said = await row('supplier_transactions', entry.entityId);
      if (said?['receipt_no'] != null) return of(kind, said!['id']);
      if (said == null) return of(kind, null);
      return of(ActivityTargetKind.supplier, said['supplier_id']);
    default:
      final table = SyncSpec.auditEntityTables[entry.entityType]!;
      return of(kind, (await row(table, entry.entityId))?['id']);
  }
}

/// Whether [session] may look at documents of [kind].
bool mayOpenActivity(UserSession session, ActivityTargetKind kind) {
  bool any(List<Permission> of) => of.any(session.allows);
  return switch (kind) {
    ActivityTargetKind.invoice ||
    ActivityTargetKind.returnDocument =>
      any(const [Permission.viewArchive]),
    ActivityTargetKind.receipt =>
      featureOn(Feature.debt) && any(const [Permission.viewDebts]),
    ActivityTargetKind.customer => featureOn(Feature.customers) &&
        any(const [Permission.viewCustomers]),
    ActivityTargetKind.product =>
      any(const [Permission.manageProducts, Permission.editPrices]),
    ActivityTargetKind.purchase ||
    ActivityTargetKind.purchaseReturn =>
      featureOn(Feature.purchases) &&
          any(const [Permission.receivePurchases, Permission.paySuppliers]),
    ActivityTargetKind.supplier ||
    ActivityTargetKind.supplierReceipt =>
      featureOn(Feature.purchases) && any(const [Permission.paySuppliers]),
    ActivityTargetKind.transfer ||
    ActivityTargetKind.stocktake =>
      featureOn(Feature.multiLocation) && any(const [Permission.viewStock]),
    ActivityTargetKind.shift => featureOn(Feature.shifts) &&
        any(const [Permission.shifts, Permission.manageShifts]),
    ActivityTargetKind.expense =>
      featureOn(Feature.profit) && any(const [Permission.manageExpenses]),
  };
}

final activityTargetProvider =
    FutureProvider.autoDispose.family<ActivityTarget?, AuditEntry>(
  (ref, entry) {
    final session = ref.watch(userSessionProvider);
    return activityTargetOf(
      ref.watch(databaseProvider).db,
      entry,
      may: (kind) => mayOpenActivity(session, kind),
    );
  },
);

String _openLabel(AppLocalizations l10n, ActivityTargetKind kind) =>
    switch (kind) {
      ActivityTargetKind.invoice => l10n.actOpenInvoice,
      ActivityTargetKind.returnDocument ||
      ActivityTargetKind.purchaseReturn =>
        l10n.actOpenReturn,
      ActivityTargetKind.receipt ||
      ActivityTargetKind.supplierReceipt =>
        l10n.actOpenReceipt,
      ActivityTargetKind.customer => l10n.actOpenCustomer,
      ActivityTargetKind.product => l10n.actOpenProduct,
      ActivityTargetKind.purchase => l10n.actOpenPurchase,
      ActivityTargetKind.supplier => l10n.actOpenSupplier,
      ActivityTargetKind.transfer => l10n.actOpenTransfer,
      ActivityTargetKind.stocktake => l10n.actOpenStocktake,
      ActivityTargetKind.shift => l10n.actOpenShift,
      ActivityTargetKind.expense => l10n.actOpenExpense,
    };

/// EVERYTHING ABOUT ONE LINE of the activity log: who, on which device, when,
/// what was before and after — and the way to its document.
class ActivityDetailsScreen extends ConsumerWidget {
  const ActivityDetailsScreen({super.key, required this.entry});

  final AuditEntry entry;

  Future<void> _open(
    BuildContext context,
    ActivityTargetKind kind,
    int id,
  ) async {
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final Widget? screen = switch (kind) {
      ActivityTargetKind.invoice => InvoiceDetailScreen(invoiceId: id),
      ActivityTargetKind.returnDocument =>
        ReturnScreen(returnId: id, copy: true),
      ActivityTargetKind.receipt => ReceiptScreen(entryId: id, copy: true),
      ActivityTargetKind.customer => CustomerDetailScreen(customerId: id),
      ActivityTargetKind.product => switch (
            await container.read(productRepositoryProvider).getById(id)) {
          final product? => ProductFormScreen(product: product),
          null => null,
        },
      ActivityTargetKind.purchase => PurchaseDetailScreen(purchaseId: id),
      ActivityTargetKind.purchaseReturn =>
        PurchaseReturnPaperScreen(returnId: id, copy: true),
      ActivityTargetKind.supplier => SupplierAccountScreen(supplierId: id),
      ActivityTargetKind.supplierReceipt =>
        SupplierReceiptScreen(entryId: id, copy: true),
      ActivityTargetKind.transfer => TransferDetailScreen(transferId: id),
      ActivityTargetKind.stocktake => StocktakeScreen(stocktakeId: id),
      ActivityTargetKind.shift => ShiftDetailScreen(shiftId: id),
      ActivityTargetKind.expense => switch (
            await container.read(expenseRepositoryProvider).get(id)) {
          final expense? => ExpenseFormScreen(expense: expense),
          null => null,
        },
    };
    if (screen == null || !navigator.mounted) return;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final text = ref.watch(activityTextProvider);
    final facts = text.facts(entry, withChanges: false);
    final changes = text.changes(entry);
    final device =
        ref.watch(whoWhereProvider).deviceInFull(l10n, entry.deviceNo);
    final multiUser = ref.watch(multiUserProvider);
    final target = ref.watch(activityTargetProvider(entry)).value;

    Widget fact(String key, IconData icon, String label, String value) =>
        ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          dense: true,
          leading: Icon(icon),
          title: Text(label, style: theme.textTheme.bodySmall),
          subtitle: Text(value, style: theme.textTheme.bodyLarge),
        );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.actDetailsTitle)),
      body: ListView(
        key: const ValueKey('activity-details'),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Icon(
                auditActionIcon(entry.action),
                size: 32,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text.title(entry),
                  key: const ValueKey('activity-details-title'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          fact(
            'activity-details-when',
            Icons.schedule,
            l10n.actDetailWhen,
            text.when(entry),
          ),
          if (multiUser || entry.userName != null)
            fact(
              'activity-details-who',
              Icons.person_outline,
              l10n.actDetailWho,
              entry.userName ?? l10n.actDetailNoUser,
            ),
          if (device != null)
            fact(
              'activity-details-where',
              Icons.phone_android,
              l10n.actDetailWhere,
              device,
            ),
          if (facts.isNotEmpty) ...[
            const Divider(),
            Text(l10n.actDetailWhat, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final (index, of) in facts.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  of,
                  key: ValueKey('activity-details-fact-$index'),
                  style: theme.textTheme.bodyLarge,
                ),
              ),
          ],
          if (changes.isNotEmpty) ...[
            const Divider(),
            Text(l10n.actDetailChanged, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final (index, change) in changes.indexed)
              _ChangeCard(
                key: ValueKey('activity-details-change-$index'),
                change: change,
              ),
          ],
          if (target != null) ...[
            const SizedBox(height: 16),
            if (target.id case final id?)
              FilledButton.tonalIcon(
                key: const ValueKey('activity-open'),
                onPressed: () => _open(context, target.kind, id),
                icon: const Icon(Icons.open_in_new),
                label: Text(_openLabel(l10n, target.kind)),
              )
            else
              Text(
                l10n.actOpenGone,
                key: const ValueKey('activity-gone'),
                style: theme.textTheme.bodyMedium,
              ),
          ],
          const SizedBox(height: 24),
          Text(
            l10n.actDetailFixed,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
        ],
      ),
    );
  }
}

/// What it was, and what it is.
class _ChangeCard extends StatelessWidget {
  const _ChangeCard({super.key, required this.change});

  final ActivityChange change;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget side(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              Text(value, style: theme.textTheme.bodyLarge),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (change.label case final label?)
              Text(label, style: theme.textTheme.titleSmall),
            if (change.before != null || change.after != null) ...[
              if (change.label != null) const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (change.before case final before?)
                    side(l10n.actDetailBefore, before),
                  if (change.before != null && change.after != null)
                    const SizedBox(width: 12),
                  if (change.after case final after?)
                    side(l10n.actDetailAfter, after),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
