import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/device_gate.dart';
import '../../config/features.dart';
import '../../core/providers.dart';
import '../../data/repositories/voucher_repository.dart';
import '../../data/sync/code_leases.dart';
import '../../domain/models/voucher.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/audit_providers.dart';
import '../stats/stats_providers.dart';

/// How many codes each card product can sell right now, by product id. A
/// product with none is absent. Empty when the feature is off.
///
/// One small query (see `idx_codes_status`) shared by every place that shows
/// a card product: the products list, the favorites bar, the sale search,
/// the quantity sheet and the cart.
final voucherAvailabilityProvider = FutureProvider<Map<int, int>>((ref) {
  if (!featureOn(Feature.vouchers)) return const <int, int>{};
  return ref.watch(voucherRepositoryProvider).availableByProduct();
});

/// WHAT A DEVICE SAYS WHEN IT HAS NO CARD TO SELL. On a counter of a shop
/// (app 1.4.2) "out of stock" would be wrong — the shop may have plenty:
/// this device has sold the block it was handed, and gets the next one the
/// moment it reaches the main device.
String cardStockOutText(AppLocalizations l10n, String name) =>
    DeviceGate.isClient ? l10n.leaseNoneHere(name) : l10n.stockOutWarning(name);

/// "… 3 wanted, 2 in stock" — on a counter: "… 2 on this device".
String cardStockShortText(
  AppLocalizations l10n,
  String name,
  String wanted,
  String available,
) =>
    DeviceGate.isClient
        ? l10n.leaseShortHere(name, wanted, available)
        : l10n.codeStockShort(name, wanted, available);

/// The short form, under a product's name.
String cardStockOutHint(AppLocalizations l10n) =>
    DeviceGate.isClient ? l10n.leaseNoneHereShort : l10n.stockOut;

/// MAIN DEVICE: what each device of the shop holds of the card stock
/// (`null` = of every product). Empty in a shop of one device.
final deviceCodesProvider =
    FutureProvider.family<List<DeviceCodes>, int?>((ref, productId) {
  if (!featureOn(Feature.vouchers) || !DeviceGate.isHub) {
    return const <DeviceCodes>[];
  }
  return CodeLeases(ref.watch(databaseProvider).db)
      .perDevice(productId: productId);
});

/// How many codes of a product a device is handed at a time.
final codeLeaseSizeProvider = FutureProvider<int>(
  (ref) => CodeLeases.size(ref.watch(databaseProvider).db),
);

/// Every card product with its available / sold / void / expired counts.
final stockOverviewProvider = FutureProvider<List<ProductStock>>(
  (ref) => ref.watch(voucherRepositoryProvider).stockOverview(),
);

/// Card products that are out of stock or at their threshold: the badge on
/// the home screen. Zero when the feature is off.
final lowStockCountProvider = FutureProvider<int>((ref) {
  if (!featureOn(Feature.vouchers)) return 0;
  return ref.watch(voucherRepositoryProvider).lowStockCount();
});

final productBatchesProvider =
    FutureProvider.family<List<VoucherBatch>, int>(
  (ref, productId) => ref.watch(voucherRepositoryProvider).batches(productId),
);

/// The codes a list has read so far — masked, never the codes themselves —
/// and whether more follow.
class CodeList {
  const CodeList({
    required this.codes,
    required this.hasMore,
    this.loadingMore = false,
  });

  final List<VoucherCodeView> codes;

  /// The last page came back full, so there is probably another one.
  final bool hasMore;

  /// A page is being read right now.
  final bool loadingMore;
}

/// A LIST OF CODES READ A PAGE AT A TIME (app 1.4.5; until then a list
/// stopped at 500 codes). Only what has been scrolled to is read, and each
/// page is found by the key of the last row, so the last page of a batch of
/// 2,000 costs what its first does.
///
/// AFTER A CHANGE — a code voided, returned to stock — the list is read
/// again AS FAR AS IT HAD GOT, not from its first page alone: the row that
/// was just changed stays where the owner's finger is.
abstract class PagedCodesNotifier extends AsyncNotifier<CodeList> {
  /// How many rows the screen has asked for so far.
  int _wanted = VoucherRepository.pageSize;

  /// Counts the times the list was read from its start: a page that was
  /// on its way when that happened belongs to the list before.
  int _read = 0;

  /// The page after [after] (null = the first).
  Future<List<VoucherCodeView>> page(
    VoucherRepository repository,
    VoucherCodeView? after,
  );

  @override
  Future<CodeList> build() async {
    final repository = ref.watch(voucherRepositoryProvider);
    _read++;
    final codes = <VoucherCodeView>[];
    var more = true;
    while (more && codes.length < _wanted) {
      final next = await page(repository, codes.lastOrNull);
      codes.addAll(next);
      more = next.length == VoucherRepository.pageSize;
    }
    return CodeList(codes: codes, hasMore: more);
  }

  /// Appends the next page. Safe to call again and again: it does nothing
  /// while a page is on its way or the end has been reached.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        state.isLoading ||
        !current.hasMore ||
        current.loadingMore ||
        current.codes.isEmpty) {
      return;
    }
    final read = _read;
    state = AsyncData(CodeList(
      codes: current.codes,
      hasMore: true,
      loadingMore: true,
    ));
    final List<VoucherCodeView> next;
    try {
      next = await page(
        ref.read(voucherRepositoryProvider),
        current.codes.last,
      );
    } on Object catch (error, stack) {
      // Shown in place of the list, like a first page that failed.
      if (ref.mounted && read == _read) {
        state = AsyncError<CodeList>(error, stack);
      }
      return;
    }
    // Read again from the start meanwhile (something changed): that
    // reading stands, this page was of the list before.
    if (!ref.mounted || read != _read) return;
    final codes = [...current.codes, ...next];
    _wanted = codes.length;
    state = AsyncData(CodeList(
      codes: codes,
      hasMore: next.length == VoucherRepository.pageSize,
    ));
  }
}

/// The codes of one batch, in the order they were loaded.
class BatchCodesNotifier extends PagedCodesNotifier {
  BatchCodesNotifier(this.batchId);

  final int batchId;

  @override
  Future<List<VoucherCodeView>> page(
    VoucherRepository repository,
    VoucherCodeView? after,
  ) =>
      repository.codesOfBatchPage(batchId, afterId: after?.id ?? 0);
}

final batchCodesProvider = AsyncNotifierProvider.autoDispose
    .family<BatchCodesNotifier, CodeList, int>(BatchCodesNotifier.new);

/// One batch with its counts — over ALL its codes, however many of them the
/// list below has read. Null when the batch is gone.
final batchFactsProvider = FutureProvider.autoDispose.family<VoucherBatch?, int>(
  (ref, batchId) => ref.watch(voucherRepositoryProvider).batchById(batchId),
);

/// The products that hold unsold codes past their expiry, with how many
/// each — counted, not listed.
final expiredProductsProvider =
    FutureProvider.autoDispose<List<ExpiredProduct>>(
  (ref) => ref.watch(voucherRepositoryProvider).expiredProducts(),
);

/// One product's expired codes, the longest expired first.
class ExpiredCodesNotifier extends PagedCodesNotifier {
  ExpiredCodesNotifier(this.productId);

  final int productId;

  @override
  Future<List<VoucherCodeView>> page(
    VoucherRepository repository,
    VoucherCodeView? after,
  ) =>
      repository.expiredCodesPage(productId, after: after);
}

final expiredCodesProvider = AsyncNotifierProvider.autoDispose
    .family<ExpiredCodesNotifier, CodeList, int>(ExpiredCodesNotifier.new);

/// Every code an invoice sold, masked — for the "Card codes" section of the
/// invoice screens. Empty when the feature is off.
final invoiceCodesProvider =
    FutureProvider.family<List<VoucherCodeView>, int>((ref, invoiceId) {
  if (!featureOn(Feature.vouchers)) return const <VoucherCodeView>[];
  return ref.watch(voucherRepositoryProvider).codesOfInvoice(invoiceId);
});

/// The codes an invoice still carries (status SOLD), masked, in print order:
/// what the on-screen preview shows in place of the real thing.
final invoicePreviewCodesProvider =
    FutureProvider.family<List<InvoiceCode>, int>((ref, invoiceId) async {
  if (!featureOn(Feature.vouchers)) return const <InvoiceCode>[];
  // Depends on the list above so one invalidation refreshes both.
  await ref.watch(invoiceCodesProvider(invoiceId).future);
  final codes =
      await ref.watch(voucherRepositoryProvider).printableCodes(invoiceId);
  // The secret is dropped here, before anything reaches a widget.
  return [for (final code in codes) code.hidden];
});

/// Call after anything that changes card stock: a sale, a loaded batch, a
/// void, a return, a deleted batch. Goes through the container so it also
/// works after the screen that caused it is gone.
void refreshVoucherData(ProviderContainer container) {
  container
    ..invalidate(voucherAvailabilityProvider)
    ..invalidate(stockOverviewProvider)
    ..invalidate(lowStockCountProvider)
    ..invalidate(deviceCodesProvider)
    ..invalidate(productBatchesProvider)
    ..invalidate(batchCodesProvider)
    ..invalidate(batchFactsProvider)
    ..invalidate(expiredProductsProvider)
    ..invalidate(expiredCodesProvider)
    ..invalidate(invoiceCodesProvider)
    ..invalidate(invoicePreviewCodesProvider)
    ..invalidate(auditLogProvider)
    // "Cards sold" and its profit.
    ..invalidate(statsReportProvider);
}
