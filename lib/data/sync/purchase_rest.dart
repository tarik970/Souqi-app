import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import '../repositories/stock_ledger.dart';
import '../repositories/sync_repository.dart';
import 'correction_claims.dart';
import 'hand_in.dart';
import 'reconcile.dart';

/// HAS ALL OF A PURCHASE ARRIVED? (app 2.0.3, the owner's decision;
/// docs/inventory-design.md §8.3.)
///
/// A purchase is one transaction on the device that made it and MANY ROWS on
/// the way: the paper, its lines, the goods, what is owed and what was paid.
/// A connection that ends between them leaves a part of it here — and after
/// a promote the rest may come only when the old main device hands in, days
/// later. Voided or corrected meanwhile, it would take back what is here and
/// not what comes afterwards (chaos seed 27055). So it is WAITED FOR: not
/// voided and not corrected until everything is here.
///
/// It is read off the rows themselves; nothing extra is written or sent:
/// - ITS LINES are numbered 0, 1, 2… and add up to its subtotal;
/// - WHAT IS OWED: one entry for what it cost, one more for a transport
///   somebody else was paid for;
/// - WHAT WAS PAID: a payment of that amount, on it or on the purchase it
///   corrected (a payment that stood stays there);
/// - ITS GOODS: every line of a counted product moved them. A product may be
///   counted only SINCE — then no goods ever come. So a missing movement
///   counts only while a device that could still bring it has not been heard
///   to the end ([_owing]).
abstract final class PurchaseRest {
  /// The name of the device the rest of purchase [purchaseId] comes from;
  /// null = everything is here (or there is nothing to wait for: a shop of
  /// one device, a purchase this device made).
  static Future<String?> waitingFor(
    DatabaseExecutor db,
    int purchaseId,
  ) async {
    final device = await waitingDevice(db, purchaseId);
    return device == null ? null : nameOf(db, device);
  }

  /// [waitingFor] as the number of the device.
  static Future<int?> waitingDevice(
    DatabaseExecutor db,
    int purchaseId,
  ) async {
    final identity = await SyncRepository(db).identity();
    if (identity == null || identity.role == DeviceRole.standalone) return null;
    final rows = await db.query(
      'purchases',
      where: 'id = ?',
      whereArgs: [purchaseId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final maker = (row['purchase_no']! as int) ~/ SyncSchema.numberSpan;
    if (maker == identity.deviceNo) return null;
    final owing = identity.role == DeviceRole.hub
        ? await _owing(db, maker, row)
        : null;
    if (await _whole(db, row, somebodyOwes: owing != null)) return null;
    return owing ?? maker;
  }

  /// MAIN DEVICE: the device that may still bring something of a purchase
  /// device [maker] made: the maker itself — it has not reconciled since
  /// the shop's epoch went up, was removed and has not handed in, or sent
  /// something and has not been heard from since — or, when the maker is not
  /// in the shop any more, an old main device that has not handed in. Null =
  /// whoever had it has told everything.
  static Future<int?> _owing(
    DatabaseExecutor db,
    int maker,
    Map<String, Object?> purchase,
  ) async {
    if ((await Reconcile.awaited(db)).contains(maker) ||
        await HandInDesk.position(db, maker) != null ||
        await CorrectionClaims.unsureMaker(db, purchase) != null) {
      return maker;
    }
    final active = await db.query(
      'devices',
      columns: ['device_no'],
      where: 'device_no = ? AND revoked_at IS NULL',
      whereArgs: [maker],
      limit: 1,
    );
    if (active.isNotEmpty) return null;
    final former = await HandInDesk.formerMainsWaiting(db);
    return former.isEmpty ? null : former.first.deviceNo;
  }

  static Future<bool> _whole(
    DatabaseExecutor db,
    Map<String, Object?> row, {
    required bool somebodyOwes,
  }) async {
    final id = row['id']! as int;
    final lines = (await db.rawQuery(
      'SELECT COUNT(*) AS n, MAX(sort_order) AS last, '
      'COALESCE(SUM(line_total_minor), 0) AS total '
      'FROM purchase_items WHERE purchase_id = ?',
      [id],
    ))
        .first;
    final count = lines['n']! as int;
    if (count == 0 ||
        lines['last'] != count - 1 ||
        lines['total'] != row['subtotal_minor']) {
      return false;
    }

    final total = row['total_minor']! as int;
    final transport = row['transport_minor']! as int;
    // The supplier is owed everything but a transport somebody else was paid
    // for (`PurchaseTotals`).
    final elsewhere = transport > 0 &&
        total ==
            (row['subtotal_minor']! as int) -
                (row['discount_minor']! as int) +
                (row['tax_minor']! as int);
    final owed = (await db.rawQuery(
      'SELECT COUNT(*) AS n FROM supplier_transactions '
      "WHERE purchase_id = ? AND type = 'PURCHASE'",
      [id],
    ))
        .first['n']! as int;
    if (owed < (total > 0 ? 1 : 0) + (elsewhere ? 1 : 0)) return false;

    // One payment for each amount that was paid. One that was taken back by
    // itself ("it turned out not to be paid") was paid all the same; while
    // somebody owes something it may be the one of the corrected purchase,
    // and this one's own is still to come.
    final paid = [
      if (row['paid_minor'] case final int amount when amount > 0) amount,
      if (elsewhere) transport,
    ];
    if (paid.isNotEmpty) {
      final there = <Object?>[];
      final seen = <int>{};
      Object? link = id;
      while (link is int && seen.add(link)) {
        for (final entry in await db.rawQuery(
          'SELECT t.amount_minor FROM supplier_transactions t '
          "WHERE t.purchase_id = ? AND t.type = 'PAYMENT' "
          '${somebodyOwes ? 'AND NOT EXISTS (SELECT 1 '
              'FROM supplier_transactions rv '
              'WHERE rv.reverses_id = t.id)' : ''}',
          [link],
        )) {
          there.add(entry['amount_minor']);
        }
        final before = await db.query(
          'purchases',
          columns: ['corrects_id'],
          where: 'id = ?',
          whereArgs: [link],
        );
        link = before.isEmpty ? null : before.first['corrects_id'];
      }
      for (final amount in paid) {
        if (!there.remove(amount)) return false;
      }
    }

    if (!somebodyOwes) return true;
    return (await db.rawQuery(
      'SELECT 1 FROM purchase_items t JOIN products p ON p.id = t.product_id '
      'WHERE t.purchase_id = ? AND t.base_qty_thousandths > 0 '
      'AND ${StockLedger.trackedSql('p')} '
      'AND NOT EXISTS (SELECT 1 FROM stock_movements m '
      "WHERE m.purchase_item_id = t.id AND m.type = 'PURCHASE') LIMIT 1",
      [id],
    ))
        .isEmpty;
  }

  /// A device by the name the shop gave it.
  static Future<String> nameOf(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    final name = rows.isEmpty ? '' : (rows.first['name'] as String?) ?? '';
    return name.isEmpty ? '#$deviceNo' : name;
  }
}
