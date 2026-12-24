import 'package:sqflite/sqflite.dart';

import '../../core/format/document_number.dart';
import '../../core/licensing/license_status.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/correction_claims.dart';
import '../sync/purchase_rest.dart';
import '../sync/sync_outbox.dart';

import 'audit_repository.dart';
import 'average_costs.dart';
import 'counter_repository.dart';
import 'currency_book.dart';
import 'purchase_switch.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';
import 'supplier_merge_repository.dart';
import 'supplier_repository.dart';
import 'sync_repository.dart';

/// Which purchases a list shows.
enum PurchaseFilter { all, pricesMissing, voided }

/// A delivery that is still being typed in on this phone.
class SavedDraft {
  const SavedDraft({
    required this.id,
    required this.draft,
    required this.updatedAt,
  });

  final int id;
  final PurchaseDraft draft;
  final DateTime updatedAt;
}

/// RECEIVING GOODS, AND PUTTING IT RIGHT (app 2.0.1,
/// docs/inventory-design.md §7.4, §8.2, §8.3).
///
/// ONE TRANSACTION writes a purchase: the paper, its goods
/// (`StockLedger.purchased`), what is owed and what was paid
/// (`SupplierRepository.post`). It works offline on every device, with a
/// number of the device's own series.
///
/// A SAVED PURCHASE IS NEVER EDITED. A mistake is VOIDED — stock and debt go
/// back, dated like the purchase — or CORRECTED: void and a new one with the
/// same date, in one step. That is also how prices that were missing are
/// filled in. Goods that go back to the supplier are a paper of their own,
/// dated today.
///
/// SEVERAL DEVICES: voiding a purchase, or returning from it, takes the main
/// device's yes once the main device has it, like an invoice
/// (`CorrectionClaims.purchase`).
class PurchaseRepository {
  PurchaseRepository(this._db, {this.guard});

  final Database _db;
  final LicenseGuard? guard;

  static const _counters = CounterRepository();

  /// Purchases a list loads at once.
  static const int pageSize = 60;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  // ---- The draft ---------------------------------------------------------------

  static const String _draftKind = 'PURCHASE';

  /// Keeps [draft] on this phone (a new one for [id] null); returns its id.
  Future<int> saveDraft(PurchaseDraft draft, {int? id}) async {
    final now = _ms(ShopClock.now());
    final row = {'content': draft.encode(), 'updated_at': now};
    if (id != null) {
      final changed = await _db.update(
        'stock_drafts',
        row,
        where: 'id = ?',
        whereArgs: [id],
      );
      if (changed > 0) return id;
    }
    return _db.insert('stock_drafts', {
      ...row,
      'kind': _draftKind,
      'created_at': now,
    });
  }

  /// The deliveries being typed in, the latest first.
  Future<List<SavedDraft>> drafts() async => [
        for (final row in await _db.query(
          'stock_drafts',
          where: 'kind = ?',
          whereArgs: [_draftKind],
          orderBy: 'updated_at DESC, id DESC',
        ))
          if (PurchaseDraft.decode(row['content']! as String)
              case final draft?)
            SavedDraft(
              id: row['id']! as int,
              draft: draft,
              updatedAt: DateTime.fromMillisecondsSinceEpoch(
                row['updated_at']! as int,
                isUtc: true,
              ),
            ),
      ];

  Future<void> deleteDraft(int id) =>
      _db.delete('stock_drafts', where: 'id = ?', whereArgs: [id]);

  /// The kept correction of purchase [purchaseId] (app 2.0.2); null = none.
  Future<SavedDraft?> correctionDraftOf(int purchaseId) async {
    for (final kept in await drafts()) {
      if (kept.draft.correctsId == purchaseId) return kept;
    }
    return null;
  }

  // ---- Receiving ------------------------------------------------------------------

  /// "RECEIVE": everything [draft] says, in one transaction — and, when it
  /// corrects a purchase ([PurchaseDraft.correctsId]), the void of the old
  /// one with it. The kept draft [draftId] goes. Returns the id of the
  /// purchase.
  ///
  /// [PurchaseException]: nothing on it, a supplier or product that is gone,
  /// no rate for its currency, a cash purchase that is not paid, more paid
  /// than it costs, a purchase that cannot be corrected any more. Nothing is
  /// written then.
  ///
  /// [anyway] = "CORRECT ANYWAY" (app 2.0.5, the owner's decision): the
  /// purchase it corrects never arrived whole ([waitingFor]). Like
  /// [voidPurchaseAnyway]: on the main device only, with the owner's PIN
  /// (the screen asks), and in the activity log with the name of the device.
  Future<int> receive(
    PurchaseDraft draft, {
    int? draftId,
    String correctionReason = '',
    bool anyway = false,
    String? approvedBy,
  }) async {
    if (draft.lines.isEmpty) {
      throw const PurchaseException(PurchaseBlocker.nothing);
    }
    for (final line in draft.lines) {
      if (line.baseThousandths <= 0) {
        throw PurchaseException(PurchaseBlocker.nothing, name: line.name);
      }
    }
    await guard?.ensureCanRecordDebt();
    return _db.transaction((txn) async {
      if (anyway && await SyncRepository(txn).role() != DeviceRole.hub) {
        throw const HubOnlyException();
      }
      final stock = await StockRepository.mayWrite(txn);
      if (!await PurchaseSwitch.isOn(txn)) {
        throw StateError('purchases are off');
      }
      var suppliers = await txn.query(
        'suppliers',
        where: 'id = ?',
        whereArgs: [draft.supplierId],
      );
      if (suppliers.isEmpty) {
        throw const PurchaseException(PurchaseBlocker.gone);
      }
      // A list kept since before its supplier was merged into another one
      // (app 2.0.5): that one's.
      final own = SyncSchema.uuidText(suppliers.first['uuid']);
      final kept = await SupplierMergeRepository.keptOf(txn, own);
      if (kept != null && kept != own) {
        final other = await txn.query(
          'suppliers',
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText(kept)],
        );
        if (other.isNotEmpty) suppliers = other;
      }
      final supplier = Supplier.fromMap(suppliers.first);
      for (final line in draft.lines) {
        final there = await txn.query(
          'products',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [line.productId],
        );
        if (there.isEmpty) {
          throw PurchaseException(PurchaseBlocker.gone, name: line.name);
        }
      }
      final book = await CurrencyBook.load(txn);
      final rate = book.rate(draft.currencyCode);
      if (rate == null) {
        throw PurchaseException(
          PurchaseBlocker.noRate,
          name: draft.currencyCode,
        );
      }
      final totals = draft.totals;
      final payment = draft.payment;
      final paid = payment?.amountMinor ?? 0;
      if (paid > totals.totalMinor) {
        throw const PurchaseException(PurchaseBlocker.paidTooMuch);
      }
      if (supplier.isCash && paid != totals.totalMinor) {
        throw const PurchaseException(PurchaseBlocker.cashMustBePaid);
      }

      // THE OLD ONE FIRST, so that what is written next stands alone.
      _Voided? old;
      if (draft.correctsId case final int corrects) {
        old = await _voidIn(
          txn,
          stock,
          corrects,
          reason: correctionReason,
          approvedBy: approvedBy,
          replacement: _PaidSame(draft, supplier),
          anyway: anyway,
        );
      }

      final at = _ms(draft.purchasedAt ?? ShopClock.now());
      // Where the goods come in: a correction's where the purchase was; else
      // the place chosen (several locations, app 2.0.2 — one that is still
      // there and switched on) or where this device sells from.
      final place = old?.locationId ??
          await _chosenPlace(txn, draft.locationId) ??
          await stock.sellsFrom();
      if (place == null) throw const PurchaseException(PurchaseBlocker.gone);
      final number = await _counters.next(txn, CounterRepository.purchaseNo);
      final id = await txn.insert('purchases', {
        'purchase_no': number,
        'supplier_id': supplier.id,
        'supplier_name': supplier.name,
        'supplier_doc_no': _blankToNull(draft.supplierDocNo),
        'supplier_doc_at':
            draft.supplierDocAt == null ? null : _ms(draft.supplierDocAt!),
        'location_id': place,
        'purchased_at': at,
        'currency_code': draft.currencyCode,
        'base_currency_code': book.baseCode,
        'rate_num': rate.numerator,
        'rate_den': rate.denominator,
        'subtotal_minor': totals.subtotalMinor,
        'discount_minor': totals.discountMinor,
        'transport_minor': totals.transportMinor,
        'tax_minor': totals.taxMinor,
        'tax_in_cost': draft.taxInCost ? 1 : 0,
        'total_minor': totals.totalMinor,
        'total_base_minor': book.toBase(totals.totalMinor, draft.currencyCode),
        'paid_minor': paid,
        'due_at': draft.dueAt == null || paid >= totals.totalMinor
            ? null
            : _ms(draft.dueAt!),
        'prices_missing': draft.pricesMissing ? 1 : 0,
        'corrects_id': draft.correctsId,
        'note': _blankToNull(draft.note),
      });
      await AuditRepository(txn).log(
        AuditAction.purchaseReceive,
        entityType: 'purchase',
        entityId: id,
        amountMinor: book.toBase(totals.totalMinor, draft.currencyCode),
        details: {
          'doc': await _docNo(txn, 'purchases', 'purchase_no', id),
          'supplier': supplier.name,
          'cash_amount': totals.totalMinor,
          'currency': draft.currencyCode,
          'products': draft.lines.length,
          'corrects': draft.correctsId == null ? null : 1,
          'note': _blankToNull(draft.note),
        },
      );
      final costs = purchaseLineCosts(draft);
      for (final (index, line) in draft.lines.indexed) {
        await txn.insert('purchase_items', {
          'purchase_id': id,
          'product_id': line.productId,
          'package_id': await _packageStill(txn, line.packageId),
          'sort_order': index,
          'product_name': line.name,
          'product_code': _blankToNull(line.code),
          'kind': line.kind.db,
          'unit_name': line.unitName,
          'qty_thousandths': line.qtyThousandths,
          'free_qty_thousandths': line.freeThousandths,
          'package_factor_thousandths': line.packageFactorThousandths,
          'base_qty_thousandths': line.baseThousandths,
          'base_unit_name': line.baseUnitName ?? line.unitName,
          'unit_price_minor': line.unitPriceMinor,
          'line_discount_minor': line.discountMinor,
          'line_total_minor': line.totalMinor,
          'cost_total_minor': costs[index],
          'expires_at': line.expiresAt == null ? null : _ms(line.expiresAt!),
          'order_item_id': await _orderLineStill(txn, line),
        });
      }

      // "In the shop before this delivery": the count of the shelf as it was
      // a moment earlier, so that what came is on top of it.
      final moved = <StockKey>{};
      for (final line in draft.lines) {
        final shelf = line.shelfThousandths;
        if (shelf == null || line.kind != ProductKind.goods) continue;
        await stock.count(
          productId: line.productId,
          locationId: place,
          countedThousandths: shelf,
          at: DateTime.fromMillisecondsSinceEpoch(at - 1, isUtc: true),
        );
        moved.add(StockKey(line.productId, place));
      }
      moved.addAll(await stock.purchased(id));

      await _postDebt(
        txn,
        book: book,
        draft: draft,
        supplier: supplier,
        purchaseId: id,
        docNo: await _docNo(txn, 'purchases', 'purchase_no', id),
        at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
        paymentStands: old?.paymentStands ?? false,
        shiftId: old?.openShiftId,
      );
      await stock.settleAsMain(moved);
      if (draftId != null) {
        await txn.delete(
          'stock_drafts',
          where: 'id = ?',
          whereArgs: [draftId],
        );
      }
      return id;
    });
  }

  /// A package that was deleted while the list was typed in: the line keeps
  /// its name and its factor.
  static Future<int?> _packageStill(DatabaseExecutor txn, int? id) async {
    if (id == null) return null;
    final rows = await txn.query(
      'product_packages',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : id;
  }

  /// The line of the order [line] is received for: of the same product — or
  /// of the one it was merged into since the list was begun, which has the
  /// same name (app 2.0.7) —, and still there (a list kept since before the
  /// shop was restored).
  static Future<int?> _orderLineStill(
    DatabaseExecutor txn,
    PurchaseLine line,
  ) async {
    if (line.orderItemId == null) return null;
    final rows = await txn.query(
      'purchase_order_items',
      columns: ['id'],
      where: 'id = ? AND (product_id = ? OR product_id IN ('
          'SELECT k.id FROM products k JOIN products p '
          'ON p.name_norm = k.name_norm WHERE p.id = ? '
          'AND (p.is_active = 0 OR k.is_active = 0)))',
      whereArgs: [line.orderItemId, line.productId, line.productId],
    );
    return rows.isEmpty ? null : line.orderItemId;
  }

  /// The number of a paper as it is read ("B-12").
  static Future<int?> _chosenPlace(DatabaseExecutor txn, int? id) async {
    if (id == null || !await StockLedger.severalPlaces(txn)) return null;
    final rows = await txn.query(
      'stock_locations',
      columns: ['id'],
      where: "id = ? AND is_active = 1 AND kind != 'TRANSIT'",
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : id;
  }

  static Future<String> _docNo(
    DatabaseExecutor txn,
    String table,
    String column,
    int id,
  ) async {
    final row = (await txn.query(
      table,
      columns: [column, 'series_prefix'],
      where: 'id = ?',
      whereArgs: [id],
    ))
        .first;
    final number = row[column]! as int;
    return documentFileNumber(
      seriesNumberOf(number),
      shownPrefixOf(row['series_prefix'] as String?, number),
    );
  }

  /// What is owed for the purchase, and what was paid at once.
  static Future<void> _postDebt(
    DatabaseExecutor txn, {
    required CurrencyBook book,
    required PurchaseDraft draft,
    required Supplier supplier,
    required int purchaseId,
    required String docNo,
    required DateTime at,
    required bool paymentStands,
    required int? shiftId,
  }) async {
    final totals = draft.totals;
    Future<void> entry(
      int supplierId,
      SupplierEntryType type,
      int amount, {
      PurchasePayment? payment,
      DateTime? dueAt,
    }) =>
        SupplierRepository.post(
          txn,
          book: book,
          supplierId: supplierId,
          type: type,
          direction: type == SupplierEntryType.purchase ? 1 : -1,
          amountMinor: amount,
          currencyCode: draft.currencyCode,
          datedAt: at,
          method: payment?.method,
          fromDrawer: payment?.fromDrawer ?? false,
          paidMinor: payment?.paidMinor,
          paidCurrencyCode: payment?.paidCurrencyCode,
          docNo: docNo,
          purchaseId: purchaseId,
          shiftId: payment == null ? null : shiftId,
          dueAt: dueAt,
        );

    final paid = draft.payment?.amountMinor ?? 0;
    if (totals.totalMinor > 0) {
      await entry(
        supplier.id,
        SupplierEntryType.purchase,
        totals.totalMinor,
        dueAt: paid >= totals.totalMinor ? null : draft.dueAt,
      );
    }
    if (paid > 0 && !paymentStands) {
      await entry(
        supplier.id,
        SupplierEntryType.payment,
        paid,
        payment: draft.payment,
      );
    }
    // Somebody else was paid for the transport, in cash: bought and paid on
    // the spot, on the built-in supplier — one way out of the drawer.
    if (draft.transportElsewhere && draft.transportMinor > 0) {
      final cash = await PurchaseSwitch.makeCashSupplier(txn);
      await entry(cash, SupplierEntryType.purchase, draft.transportMinor);
      await entry(
        cash,
        SupplierEntryType.payment,
        draft.transportMinor,
        payment: PurchasePayment(amountMinor: draft.transportMinor),
      );
    }
  }

  // ---- A purchase of a shop with several devices --------------------------------------

  /// Null = this device may void or return from the purchase [uuid];
  /// otherwise why not — the rule of an invoice
  /// (`InvoiceCorrectionRepository`): freely what the main device has not
  /// seen, everything else with its yes.
  static Future<HubOnlyReason?> _refusal(
    DatabaseExecutor db,
    Object? uuid, {
    bool deciding = false,
  }) async {
    final sync = SyncRepository(db);
    final role = await sync.role();
    if (role == DeviceRole.standalone) return null;
    if (role == DeviceRole.hub) {
      return await CorrectionClaims.busy(
        db,
        uuid,
        kind: CorrectionClaims.purchase,
      )
          ? HubOnlyReason.beingCorrected
          : null;
    }
    if (await SyncOutbox.isPrivate(db, 'purchases', uuid)) return null;
    if (await CorrectionClaims.holds(db, CorrectionClaims.purchase, uuid)) {
      return null;
    }
    if (deciding) return HubOnlyReason.needsHub;
    return await sync.hubReachable() ? null : HubOnlyReason.needsHub;
  }

  Future<Object?> _uuidOf(int purchaseId) async {
    final rows = await _db.query(
      'purchases',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [purchaseId],
    );
    return rows.isEmpty ? null : rows.first['uuid'];
  }

  /// Why this device does not correct [purchaseId] right now — for a screen,
  /// before it asks anything.
  Future<HubOnlyReason?> clientRefusal(int purchaseId) async {
    final uuid = await _uuidOf(purchaseId);
    return uuid == null ? null : _refusal(_db, uuid);
  }

  /// MAIN DEVICE: the name of the device [purchaseId] is busy with; null =
  /// nobody.
  Future<String?> correctingDevice(int purchaseId) async =>
      CorrectionClaims.busyWith(
        _db,
        await _uuidOf(purchaseId),
        kind: CorrectionClaims.purchase,
      );

  /// The uuid (text) to ask the main device for before [purchaseId] is
  /// corrected from here; null = nothing is asked.
  Future<String?> needsClaim(int purchaseId) async {
    if (await SyncRepository(_db).role() != DeviceRole.client) return null;
    final uuid = await _uuidOf(purchaseId);
    if (uuid == null || await SyncOutbox.isPrivate(_db, 'purchases', uuid)) {
      return null;
    }
    return SyncSchema.uuidText(uuid);
  }

  static Future<void> _corrected(DatabaseExecutor txn, Object? uuid) async {
    if (await SyncRepository(txn).role() != DeviceRole.client) return;
    if (await CorrectionClaims.holds(txn, CorrectionClaims.purchase, uuid)) {
      await CorrectionClaims.made(txn, CorrectionClaims.purchase, uuid);
    }
  }

  // ---- Void --------------------------------------------------------------------------

  /// VOIDS [purchaseId]: it was entered by mistake. Its goods and its debt
  /// go back, dated like it; money that was paid for it comes back into the
  /// drawer it was taken from, today. Refused once something of it went back
  /// to the supplier, and while a part of it has not arrived here yet
  /// ([waitingFor]).
  Future<void> voidPurchase(
    int purchaseId, {
    required String reason,
    String? approvedBy,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      final stock = await StockRepository.mayWrite(txn);
      await _voidIn(
        txn,
        stock,
        purchaseId,
        reason: reason.trim(),
        approvedBy: approvedBy,
      );
    });
  }

  /// ON THE MAIN DEVICE: the device a purchase that is still to be voided
  /// waits for ([waitingFor]) — it can be voided without the rest
  /// ([voidPurchaseAnyway]), or corrected ([receive] with `anyway`). Null =
  /// nothing is missing, or this is not the main device.
  Future<String?> voidableAnyway(int purchaseId) async {
    if (await SyncRepository(_db).role() != DeviceRole.hub) return null;
    if (await blockerOf(purchaseId) != null) return null;
    return PurchaseRest.waitingFor(_db, purchaseId);
  }

  /// "VOID ANYWAY" (app 2.0.4, the owner's decision): a purchase of which a
  /// part never arrived, because the device that has the rest does not come
  /// back ([waitingFor]). ON THE MAIN DEVICE ONLY, with the owner's PIN (the
  /// screen asks); written to the activity log with the name of the device.
  ///
  /// Whatever of the purchase arrives after all is taken back as it comes
  /// ([finishForcedVoids]): a purchase voided this way keeps nothing — no
  /// goods, no debt, no payment.
  Future<void> voidPurchaseAnyway(
    int purchaseId, {
    required String reason,
    String? approvedBy,
  }) async {
    if (reason.trim().isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'a reason is required');
    }
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      if (await SyncRepository(txn).role() != DeviceRole.hub) {
        throw const HubOnlyException();
      }
      await _voidIn(
        txn,
        await StockRepository.mayWrite(txn),
        purchaseId,
        reason: reason.trim(),
        approvedBy: approvedBy,
        anyway: true,
      );
    });
  }

  /// MAIN DEVICE, after rows of a device were taken: [purchases] (uuids,
  /// hex) got rows. Where one of them was voided although a part was missing
  /// ([voidPurchaseAnyway], or corrected so) — or is the purchase such a one
  /// corrected —,
  /// what has now arrived is taken back too. Under calculated ids, so
  /// nothing is taken back twice. The log says which purchases they are: it
  /// is never deleted from, and it goes with the shop to a new main device.
  static Future<void> finishForcedVoids(
    DatabaseExecutor txn,
    Set<String> purchases,
  ) async {
    if (purchases.isEmpty) return;
    final forced = await txn.rawQuery(
      'SELECT DISTINCT p.id, p.void_reason FROM audit_log a '
      'JOIN purchases p ON p.id = a.entity_id '
      "WHERE a.action IN (?, ?) AND a.entity_type = 'purchase' "
      'AND p.voided_at IS NOT NULL',
      [
        AuditAction.purchaseVoidAnyway.db,
        AuditAction.purchaseCorrectAnyway.db,
      ],
    );
    for (final row in forced) {
      final id = row['id']! as int;
      final chain = await _chainOf(txn, id);
      if (!chain.any((one) => purchases.contains(one.uuid))) continue;
      if (await StockLedger.open(txn) case final stock?) {
        await stock.settleAsMain({
          ...await stock.purchaseVoided(id),
          ...await stock.purchaseReturnsUndone(id),
        });
      }
      for (final entry in await _standingEntries(txn, chain)) {
        await SupplierRepository.cancel(
          txn,
          entry,
          reason: (row['void_reason'] as String?) ?? '',
        );
      }
    }
  }

  /// [purchaseId] and the purchases it corrected, one after the other.
  static Future<List<({int id, String uuid})>> _chainOf(
    DatabaseExecutor txn,
    int purchaseId,
  ) async {
    final chain = <({int id, String uuid})>[];
    Object? link = purchaseId;
    while (link is int && !chain.any((one) => one.id == link)) {
      final rows = await txn.query(
        'purchases',
        columns: ['uuid', 'corrects_id'],
        where: 'id = ?',
        whereArgs: [link],
      );
      if (rows.isEmpty) break;
      chain.add((id: link, uuid: SyncSchema.uuidText(rows.first['uuid'])));
      link = rows.first['corrects_id'];
    }
    return chain;
  }

  /// What is owed and what was paid on [chain] and was not taken back yet —
  /// also a payment that was made with a purchase a later one corrected, and
  /// stood.
  static Future<List<Map<String, Object?>>> _standingEntries(
    DatabaseExecutor txn,
    List<({int id, String uuid})> chain,
  ) async =>
      [
        for (final one in chain)
          ...await txn.rawQuery(
            'SELECT t.*, (SELECT s.closed_at IS NULL FROM shifts s '
            'WHERE s.id = t.shift_id) AS shift_open, '
            '(SELECT s.is_cash FROM suppliers s '
            'WHERE s.id = t.supplier_id) AS to_cash '
            'FROM supplier_transactions t '
            "WHERE t.purchase_id = ? AND t.type != 'REVERSAL' "
            'AND NOT EXISTS (SELECT 1 FROM supplier_transactions rv '
            'WHERE rv.reverses_id = t.id) ORDER BY t.id',
            [one.id],
          ),
      ];

  /// The same inside [txn] (the owner's review list: "it is one delivery"),
  /// on the main device — also when the shop has stopped keeping stock since
  /// it was asked: the debt and the goods were written down twice all the
  /// same (app 2.0.6, chaos 29967).
  static Future<void> voidIn(
    Transaction txn,
    int purchaseId, {
    required String reason,
    String? approvedBy,
  }) async {
    await _voidIn(
      txn,
      await StockLedger.forPapers(txn),
      purchaseId,
      reason: reason,
      approvedBy: approvedBy,
    );
  }

  /// What may stand in the way of voiding [purchaseId]; null = nothing.
  Future<PurchaseBlocker?> blockerOf(int purchaseId) async {
    final rows = await _purchaseRows(_db, purchaseId);
    return rows.isEmpty ? PurchaseBlocker.gone : _blocker(rows.first);
  }

  /// The device the rest of [purchaseId] is still to come from: until then
  /// it is neither voided nor corrected here (app 2.0.3, [PurchaseRest]).
  /// Null = everything of it is here.
  Future<String?> waitingFor(int purchaseId) =>
      PurchaseRest.waitingFor(_db, purchaseId);

  static PurchaseBlocker? _blocker(Map<String, Object?> row) =>
      row['voided_at'] != null
          ? PurchaseBlocker.alreadyVoided
          : row['has_returns'] == 1
              ? PurchaseBlocker.hasReturns
              : null;

  static Future<List<Map<String, Object?>>> _purchaseRows(
    DatabaseExecutor db,
    int id,
  ) =>
      db.rawQuery('$_select WHERE p.id = ?', [id]);

  static const String _select = 'SELECT p.*, s.is_cash AS supplier_is_cash, '
      'EXISTS (SELECT 1 FROM purchase_returns r WHERE r.purchase_id = p.id) '
      'AS has_returns FROM purchases p '
      'LEFT JOIN suppliers s ON s.id = p.supplier_id';

  static Future<_Voided> _voidIn(
    DatabaseExecutor txn,
    StockLedger stock,
    int purchaseId, {
    required String reason,
    String? approvedBy,
    _PaidSame? replacement,
    bool anyway = false,
  }) async {
    final rows = await _purchaseRows(txn, purchaseId);
    if (rows.isEmpty) throw const PurchaseException(PurchaseBlocker.gone);
    final row = rows.first;
    var refusal = await _refusal(txn, row['uuid'], deciding: true);
    final blocker = _blocker(row);
    // VOIDED WITHOUT THE REST: then the device that has it does not stand in
    // the way either — it may believe the purchase its own, or hold the
    // right to correct it, and is not coming back. Another device at it does.
    int? without;
    if (anyway && blocker == null) {
      without = await PurchaseRest.waitingDevice(txn, purchaseId);
      final uuid = row['uuid'];
      const kind = CorrectionClaims.purchase;
      final holder = await CorrectionClaims.holder(txn, kind, uuid);
      if (without != null && (holder == null || holder == without)) {
        refusal = null;
        if (holder != null) await CorrectionClaims.done(txn, kind, uuid);
      }
    }
    // Only a part of it is here: what comes later would stay. (Said before
    // "a device is at it": the same device, and the truer reason. A counter
    // asks for the purchase first — with the yes comes what is missing.)
    if (blocker == null &&
        without == null &&
        refusal != HubOnlyReason.needsHub) {
      if (await PurchaseRest.waitingFor(txn, purchaseId) case final device?) {
        throw PurchaseException(PurchaseBlocker.waiting, name: device);
      }
    }
    if (refusal != null) throw HubOnlyException(refusal);
    if (blocker != null) throw PurchaseException(blocker);

    final at = ShopClock.now();
    final user = await txn.query('local_state', columns: ['user_id'], limit: 1);
    await txn.update(
      'purchases',
      {
        'voided_at': _ms(at),
        'void_reason': _blankToNull(reason),
        'voided_by_user_id': user.isEmpty ? null : user.first['user_id'],
      },
      where: 'id = ? AND voided_at IS NULL',
      whereArgs: [purchaseId],
    );
    await stock.settleAsMain(await stock.purchaseVoided(purchaseId));

    // What is owed and what was paid — also a payment that was made with the
    // purchase THIS one corrected, and stood.
    final entries =
        await _standingEntries(txn, await _chainOf(txn, purchaseId));
    final payments = [
      for (final entry in entries)
        if (entry['type'] == SupplierEntryType.payment.db) entry,
    ];
    // A CORRECTION THAT LEAVES THE PAYMENT AS IT WAS LEAVES IT ALONE: the
    // money changed hands once, and its receipt stays true. (Not without the
    // rest: nothing at all stays on such a purchase, whatever still comes —
    // [finishForcedVoids] — so the new one brings its own payment.)
    final stands = replacement != null &&
        without == null &&
        payments.length == 1 &&
        replacement.sameAs(payments.first, supplierId: row['supplier_id']);
    int? openShift;
    for (final entry in entries) {
      if (stands && identical(entry, payments.first)) continue;
      await SupplierRepository.cancel(txn, entry, reason: reason);
      // Corrected by somebody without a shift: the money stays in the drawer
      // it was taken from, as long as that one is open.
      if (entry['from_drawer'] == 1 && entry['shift_open'] == 1) {
        openShift ??= entry['shift_id'] as int?;
      }
    }
    await _corrected(txn, row['uuid']);
    final number = row['purchase_no']! as int;
    await AuditRepository(txn).log(
      without == null
          ? AuditAction.purchaseVoid
          : replacement == null
              ? AuditAction.purchaseVoidAnyway
              : AuditAction.purchaseCorrectAnyway,
      entityType: 'purchase',
      entityId: purchaseId,
      details: {
        // Whose part of it never arrived.
        if (without != null)
          'device_name': await PurchaseRest.nameOf(txn, without),
        'doc': documentFileNumber(
          seriesNumberOf(number),
          shownPrefixOf(row['series_prefix'] as String?, number),
        ),
        'supplier': row['supplier_name'],
        'cash_amount': row['total_minor'],
        'currency': row['currency_code'],
        'corrected': replacement == null ? null : 1,
        'reason': _blankToNull(reason),
        'approved_by': approvedBy,
      },
    );
    final mine = (await txn.rawQuery('SELECT ${SyncSchema.openShiftSql} AS id'))
        .first['id'];
    return _Voided(
      locationId: row['location_id'] as int?,
      paymentStands: stands,
      openShiftId: mine == null ? openShift : null,
    );
  }

  // ---- Back to the supplier -------------------------------------------------------------

  /// GOODS GO BACK to the supplier, today: [quantities] (line id → base
  /// units, in thousandths) of [purchaseId], up to what is left of each
  /// line, at the price that was paid. [cashMinor] of it is given back at
  /// once — into the drawer with [toDrawer] —, the rest is owed less.
  /// Returns the id of the paper.
  Future<int> returnGoods(
    int purchaseId,
    Map<int, int> quantities, {
    int cashMinor = 0,
    PaymentMethod method = PaymentMethod.cash,
    bool toDrawer = true,
    String reason = '',
    DateTime? at,
  }) async {
    final wanted = {
      for (final MapEntry(:key, :value) in quantities.entries)
        if (value > 0) key: value,
    };
    if (wanted.isEmpty) throw const PurchaseException(PurchaseBlocker.nothing);
    await guard?.ensureCanRecordDebt();
    return _db.transaction((txn) async {
      final stock = await StockRepository.mayWrite(txn);
      final purchase = await _load(txn, purchaseId);
      if (purchase == null) throw const PurchaseException(PurchaseBlocker.gone);
      final uuid = (await txn.query(
        'purchases',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [purchaseId],
      ))
          .first['uuid'];
      final refusal = await _refusal(txn, uuid, deciding: true);
      if (refusal != null) throw HubOnlyException(refusal);
      if (purchase.isVoided) {
        throw const PurchaseException(PurchaseBlocker.alreadyVoided);
      }
      final lines = returnLinesOf(purchase, wanted);
      final total = lines.fold(0, (sum, line) => sum + (line.totalMinor ?? 0));
      if (cashMinor < 0 || cashMinor > total) {
        throw const PurchaseException(PurchaseBlocker.paidTooMuch);
      }
      if (purchase.supplierIsCash && cashMinor != total) {
        throw const PurchaseException(PurchaseBlocker.cashMustBePaid);
      }
      final when = at ?? ShopClock.now();
      final number =
          await _counters.next(txn, CounterRepository.purchaseReturnNo);
      final id = await txn.insert('purchase_returns', {
        'return_no': number,
        'purchase_id': purchaseId,
        'supplier_id': purchase.supplierId,
        'supplier_name': purchase.supplierName,
        'location_id': purchase.locationId,
        'returned_at': _ms(when),
        'currency_code': purchase.currencyCode,
        'base_currency_code': purchase.baseCurrencyCode,
        'rate_num': purchase.rate.numerator,
        'rate_den': purchase.rate.denominator,
        'total_minor': total,
        'total_base_minor': await _inBase(txn, purchase, total),
        'refund_method': cashMinor > 0 ? method.db : null,
        'cash_minor': cashMinor,
        'reason': _blankToNull(reason),
      });
      for (final (index, line) in lines.indexed) {
        await txn.insert('purchase_return_items', {
          'purchase_return_id': id,
          'purchase_item_id': line.item.id,
          'product_id': line.item.productId,
          'sort_order': index,
          'product_name': line.item.name,
          'unit_name': line.item.baseUnitName,
          'qty_thousandths': line.baseThousandths,
          'base_qty_thousandths': line.baseThousandths,
          'base_unit_name': line.item.baseUnitName,
          'total_minor': line.totalMinor,
        });
      }
      final docNo = await _docNo(txn, 'purchase_returns', 'return_no', id);
      final book = await CurrencyBook.load(txn);
      Future<void> entry(
        SupplierEntryType type,
        int direction,
        int amount,
      ) =>
          SupplierRepository.post(
            txn,
            book: book,
            supplierId: purchase.supplierId,
            type: type,
            direction: direction,
            amountMinor: amount,
            currencyCode: purchase.currencyCode,
            datedAt: when,
            method: method,
            fromDrawer: type == SupplierEntryType.refund && toDrawer,
            docNo: docNo,
            purchaseId: purchaseId,
            purchaseReturnId: id,
          );
      if (total > 0) await entry(SupplierEntryType.purchaseReturn, -1, total);
      if (cashMinor > 0) await entry(SupplierEntryType.refund, 1, cashMinor);
      await stock.settleAsMain(await stock.purchaseReturned(id));
      await _corrected(txn, uuid);
      await AuditRepository(txn).log(
        AuditAction.purchaseReturn,
        entityType: 'purchase_return',
        entityId: id,
        details: {
          'doc': docNo,
          'supplier': purchase.supplierName,
          'cash_amount': total,
          'currency': purchase.currencyCode,
          'reason': _blankToNull(reason),
        },
      );
      return id;
    });
  }

  static Future<int> _inBase(
    DatabaseExecutor db,
    Purchase purchase,
    int minor,
  ) async {
    if (purchase.currencyCode == purchase.baseCurrencyCode) return minor;
    final book = await CurrencyBook.load(db);
    return toBaseMinor(
      amountMinor: minor,
      fromDecimals: book.decimals(purchase.currencyCode),
      fromRate: purchase.rate,
      baseDecimals: book.decimals(purchase.baseCurrencyCode),
    );
  }

  /// WHAT GOES BACK, and what the supplier owes for it: of each line its
  /// share of what was paid (`purchaseLineOwed`), handed out cumulatively —
  /// the returns of a line add up to exactly the line.
  static List<({PurchaseItem item, int baseThousandths, int? totalMinor})>
      returnLinesOf(Purchase purchase, Map<int, int> quantities) {
    final owed = purchaseLineOwed(purchase);
    final out = <({PurchaseItem item, int baseThousandths, int? totalMinor})>[];
    for (final (index, item) in purchase.items.indexed) {
      final qty = quantities[item.id] ?? 0;
      if (qty <= 0) continue;
      if (qty > item.returnableThousandths) {
        throw PurchaseException(PurchaseBlocker.tooMuch, name: item.name);
      }
      out.add((
        item: item,
        baseThousandths: qty,
        totalMinor: item.totalMinor == null
            ? null
            : returnedShareMinor(
                totalMinor: owed[index],
                soldQty: item.baseThousandths,
                returnedBefore: item.returnedThousandths,
                returning: qty,
              ),
      ));
    }
    if (out.isEmpty) throw const PurchaseException(PurchaseBlocker.nothing);
    return out;
  }

  // ---- Reading ------------------------------------------------------------------------------

  static Future<Purchase?> _load(DatabaseExecutor db, int id) async {
    final rows = await _purchaseRows(db, id);
    if (rows.isEmpty) return null;
    final items = await db.rawQuery(
      'SELECT t.*, COALESCE(p.sold_from_code_stock, 0) AS from_code_stock, '
      '(SELECT COALESCE(SUM(r.base_qty_thousandths), 0) '
      'FROM purchase_return_items r WHERE r.purchase_item_id = t.id) '
      'AS returned_thousandths, '
      '(SELECT COALESCE(SUM(b.code_count), 0) FROM voucher_batches b '
      'WHERE b.purchase_item_id = t.id) AS codes_loaded '
      'FROM purchase_items t LEFT JOIN products p ON p.id = t.product_id '
      'WHERE t.purchase_id = ? ORDER BY t.sort_order, t.id',
      [id],
    );
    return Purchase.fromMap(
      rows.first,
      items: [for (final item in items) PurchaseItem.fromMap(item)],
    );
  }

  Future<Purchase?> byId(int id) => _load(_db, id);

  /// Purchases, the latest first (without their lines). [query]: a number
  /// ("B-12"), the supplier's number, or a supplier's name.
  Future<List<Purchase>> list({
    PurchaseFilter filter = PurchaseFilter.all,
    int? supplierId,
    String query = '',
    DateTime? from,
    DateTime? to,
    int limit = pageSize,
    int offset = 0,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    switch (filter) {
      case PurchaseFilter.all:
        break;
      case PurchaseFilter.pricesMissing:
        where.add('p.prices_missing = 1 AND p.voided_at IS NULL');
      case PurchaseFilter.voided:
        where.add('p.voided_at IS NOT NULL');
    }
    if (supplierId != null) {
      where.add('p.supplier_id = ?');
      args.add(supplierId);
    }
    if (from != null) {
      where.add('p.purchased_at >= ?');
      args.add(_ms(from));
    }
    if (to != null) {
      where.add('p.purchased_at < ?');
      args.add(_ms(to));
    }
    final text = query.trim();
    if (text.isNotEmpty) {
      String like(String value) =>
          '%${value.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%';
      final typed = TypedDocumentNumber.parse(normalizeDigits(text));
      where.add("(p.supplier_doc_no LIKE ? ESCAPE '!' "
          "OR s.name_norm LIKE ? ESCAPE '!'"
          '${typed == null ? '' : ' OR p.series_no = ?'})');
      args
        ..add(like(text))
        ..add(like(normalizeName(text)));
      if (typed != null) args.add(typed.seriesNo);
    }
    final rows = await _db.rawQuery(
      '$_select ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY p.purchased_at DESC, p.id DESC LIMIT ? OFFSET ?',
      [...args, limit, offset],
    );
    return [for (final row in rows) Purchase.fromMap(row)];
  }

  /// How many purchases wait for their prices.
  Future<int> pricesMissingCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM purchases '
          'WHERE prices_missing = 1 AND voided_at IS NULL',
        ),
      ) ??
      0;

  /// The purchase that corrected [purchaseId], if one did.
  Future<int?> correctedBy(int purchaseId) async {
    final rows = await _db.query(
      'purchases',
      columns: ['id'],
      where: 'corrects_id = ?',
      whereArgs: [purchaseId],
      orderBy: 'id DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['id']! as int;
  }

  static const String _returnSelect =
      'SELECT r.*, p.purchase_no, p.series_prefix AS purchase_prefix, '
      's.is_cash AS supplier_is_cash FROM purchase_returns r '
      'LEFT JOIN purchases p ON p.id = r.purchase_id '
      'LEFT JOIN suppliers s ON s.id = r.supplier_id';

  Future<PurchaseReturn?> returnById(int id) async {
    final rows = await _db.rawQuery('$_returnSelect WHERE r.id = ?', [id]);
    if (rows.isEmpty) return null;
    return PurchaseReturn.fromMap(
      rows.first,
      items: [
        for (final item in await _db.query(
          'purchase_return_items',
          where: 'purchase_return_id = ?',
          whereArgs: [id],
          orderBy: 'sort_order, id',
        ))
          PurchaseReturnItem.fromMap(item),
      ],
    );
  }

  /// What went back of [purchaseId], the latest first.
  Future<List<PurchaseReturn>> returnsOf(int purchaseId) async => [
        for (final row in await _db.rawQuery(
          '$_returnSelect WHERE r.purchase_id = ? '
          'ORDER BY r.returned_at DESC, r.id DESC',
          [purchaseId],
        ))
          PurchaseReturn.fromMap(row),
      ];

  /// "ENTERED ALREADY?": a purchase from [supplierId] with the same number
  /// on the supplier's paper, not voided.
  Future<Purchase?> sameDelivery({
    required int supplierId,
    required String supplierDocNo,
    int? exceptId,
  }) async {
    final number = supplierDocNo.trim();
    if (number.isEmpty) return null;
    final rows = await _db.rawQuery(
      '$_select WHERE p.supplier_id = ? AND p.supplier_doc_no = ? '
      'AND p.voided_at IS NULL AND p.id <> ? AND s.is_cash = 0 LIMIT 1',
      [supplierId, number, exceptId ?? 0],
    );
    return rows.isEmpty ? null : Purchase.fromMap(rows.first);
  }

  /// [purchase] as a draft again: what "Correct" starts from. Same lines,
  /// same date, the same payment.
  ///
  /// [incomplete]: a part of it never arrived. The paper says how much was
  /// paid; where that payment is among what is missing, it is filled in as
  /// cash that did not come out of a drawer — the drawer of the device that
  /// is away is not this one's, and whoever corrects sees it and can say
  /// otherwise.
  Future<PurchaseDraft> draftToCorrect(
    Purchase purchase, {
    bool incomplete = false,
  }) async {
    final payments = await _db.rawQuery(
      'SELECT t.* FROM supplier_transactions t '
      // (On the account it was written on, which may have been merged into
      // this one since — but never the transport somebody else was paid.)
      'WHERE (t.supplier_id = ? OR NOT EXISTS (SELECT 1 FROM suppliers s '
      "WHERE s.id = t.supplier_id AND s.is_cash = 1)) AND t.type = 'PAYMENT' "
      'AND t.doc_no IS NOT NULL AND t.purchase_id IN '
      '(${(await _chain(purchase.id)).join(', ')}) '
      'AND NOT EXISTS (SELECT 1 FROM supplier_transactions rv '
      'WHERE rv.reverses_id = t.id) ORDER BY t.id',
      [purchase.supplierId],
    );
    // (The transport of a cash purchase is a payment to the same supplier.)
    final paid = purchase.paidMinor == 0
        ? null
        : payments
            .where((row) => row['amount_minor'] == purchase.paidMinor)
            .firstOrNull;
    final neverCame = incomplete &&
        paid == null &&
        purchase.paidMinor > 0 &&
        // (One that is here and was taken back was "not paid after all".)
        (await _db.rawQuery(
          "SELECT 1 FROM supplier_transactions WHERE type = 'PAYMENT' "
          'AND amount_minor = ? AND purchase_id IN '
          '(${(await _chain(purchase.id)).join(', ')}) LIMIT 1',
          [purchase.paidMinor],
        ))
            .isEmpty;
    return PurchaseDraft(
      supplierId: purchase.supplierId,
      supplierDocNo: purchase.supplierDocNo,
      supplierDocAt: purchase.supplierDocAt,
      purchasedAt: purchase.purchasedAt,
      currencyCode: purchase.currencyCode,
      lines: [
        for (final item in purchase.items)
          if (item.productId case final int productId)
            PurchaseLine(
              productId: productId,
              name: item.name,
              code: item.code,
              kind: item.kind,
              fromCodeStock: item.fromCodeStock,
              packageId: item.packageId,
              packageFactorThousandths: item.packageFactorThousandths,
              unitName: item.unitName,
              baseUnitName: item.baseUnitName,
              qtyThousandths: item.qtyThousandths,
              freeThousandths: item.freeThousandths,
              priceMinor: item.unitPriceMinor,
              discountMinor: item.discountMinor,
              expiresAt: item.expiresAt,
              orderItemId: item.orderItemId,
            ),
      ],
      discountMinor: purchase.discountMinor,
      transportMinor: purchase.transportMinor,
      transportElsewhere: purchase.transportElsewhere,
      taxMinor: purchase.taxMinor,
      taxInCost: purchase.taxInCost,
      payment: paid == null
          ? neverCame
              ? PurchasePayment(
                  amountMinor: purchase.paidMinor,
                  method: PaymentMethod.cash,
                  fromDrawer: false,
                )
              : null
          : PurchasePayment(
              amountMinor: paid['amount_minor']! as int,
              method:
                  PaymentMethod.fromDb(paid['payment_method'] as String?) ??
                      PaymentMethod.cash,
              fromDrawer: paid['from_drawer'] == 1,
              paidMinor: paid['paid_minor'] as int?,
              paidCurrencyCode: paid['paid_currency_code'] as String?,
            ),
      dueAt: purchase.dueAt,
      note: purchase.note,
      correctsId: purchase.id,
    );
  }

  /// [purchaseId] and the purchases it corrected, one after the other.
  Future<List<int>> _chain(int purchaseId) async {
    final out = <int>[];
    Object? at = purchaseId;
    while (at is int && !out.contains(at)) {
      out.add(at);
      final rows = await _db.query(
        'purchases',
        columns: ['corrects_id'],
        where: 'id = ?',
        whereArgs: [at],
      );
      at = rows.isEmpty ? null : rows.first['corrects_id'];
    }
    return out;
  }

  // ---- Prices that changed ------------------------------------------------------------------

  /// WHAT COSTS MORE OR LESS BECAUSE OF [purchaseId]: every product of it
  /// whose cost it changed — by a thousandth or more — with today's price
  /// and the one that keeps the margin. A package with a price of its own is
  /// a line of its own.
  Future<List<ChangedCost>> changedCosts(int purchaseId) async {
    final items = await _db.query(
      'purchase_items',
      columns: ['id', 'product_id'],
      where: 'purchase_id = ? AND product_id IS NOT NULL '
          'AND cost_total_minor IS NOT NULL',
      whereArgs: [purchaseId],
      orderBy: 'sort_order, id',
    );
    final lines = <int, Set<int>>{};
    for (final item in items) {
      (lines[item['product_id']! as int] ??= {}).add(item['id']! as int);
    }
    final book = await CurrencyBook.load(_db);
    final out = <ChangedCost>[];
    for (final MapEntry(key: productId, value: ids) in lines.entries) {
      final now = await AverageCosts.of(_db, productId);
      final cost = now.averageE6;
      final code = now.currencyCode;
      if (cost == null || code == null) continue;
      var before =
          await AverageCosts.of(_db, productId, withoutLines: ids);
      if (before.averageE6 == null) {
        before = await AverageCosts.ownOf(_db, productId);
      }
      int? old = before.averageE6;
      if (old != null && before.currencyCode != code) {
        old = book.convert(old, from: before.currencyCode!, to: code);
      }
      if (old != null && (cost - old).abs() * 1000 < old) continue;
      final product = (await _db.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
      ))
          .first;
      if (product['is_active'] != 1) continue;
      void add(int priceMinor, {int factor = 1000, int? packageId, int? unit}) {
        int scaled(int value) => (value * factor / 1000).round();
        final newCost = scaled(cost);
        final oldCost = old == null ? null : scaled(old);
        final priceCode = product['currency_code']! as String;
        final priceRate = book.rate(priceCode);
        final costRate = book.rate(code);
        out.add(
          ChangedCost(
            productId: productId,
            packageId: packageId,
            unitId: unit,
            name: product['name']! as String,
            priceMinor: priceMinor,
            priceCurrencyCode: priceCode,
            costCurrencyCode: code,
            newCostE6: newCost,
            oldCostE6: oldCost,
            marginBp: priceRate == null || costRate == null
                ? null
                : marginBpOf(
                    priceMinor: priceMinor,
                    priceDecimals: book.decimals(priceCode),
                    priceRate: priceRate,
                    costE6: newCost,
                    costDecimals: book.decimals(code),
                    costRate: costRate,
                  ),
            suggestedMinor: oldCost == null || priceMinor <= 0
                ? null
                : priceKeepingMargin(
                    priceMinor: priceMinor,
                    oldCostE6: oldCost,
                    newCostE6: newCost,
                  ),
          ),
        );
      }

      add(product['price_minor']! as int);
      for (final package in await _db.query(
        'product_packages',
        where: 'product_id = ? AND price_minor IS NOT NULL',
        whereArgs: [productId],
        orderBy: 'sort_order, id',
      )) {
        add(
          package['price_minor']! as int,
          factor: package['factor_thousandths']! as int,
          packageId: package['id']! as int,
          unit: package['unit_id'] as int?,
        );
      }
    }
    return out;
  }
}

/// What voiding left for the purchase that takes its place.
class _Voided {
  const _Voided({
    required this.locationId,
    required this.paymentStands,
    required this.openShiftId,
  });

  final int? locationId;
  final bool paymentStands;

  /// The open shift the old payment came out of, when whoever corrects has
  /// none of their own.
  final int? openShiftId;
}

/// Whether a correction pays exactly what was paid.
class _PaidSame {
  const _PaidSame(this.draft, this.supplier);

  final PurchaseDraft draft;
  final Supplier supplier;

  /// [supplierId]: whose the purchase is that is corrected — its payment may
  /// stand on an account that was merged into that one since.
  bool sameAs(Map<String, Object?> entry, {Object? supplierId}) {
    final payment = draft.payment;
    return payment != null &&
        !supplier.isCash &&
        payment.amountMinor > 0 &&
        (entry['supplier_id'] == supplier.id ||
            supplierId == supplier.id && entry['to_cash'] != 1) &&
        entry['currency_code'] == draft.currencyCode &&
        entry['amount_minor'] == payment.amountMinor &&
        entry['payment_method'] == payment.method.db &&
        (entry['from_drawer'] == 1) ==
            (payment.fromDrawer && payment.method == PaymentMethod.cash) &&
        entry['paid_minor'] == payment.paidMinor &&
        entry['paid_currency_code'] == payment.paidCurrencyCode;
  }
}
