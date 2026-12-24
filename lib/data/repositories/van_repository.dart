import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/transfer.dart';
import '../../domain/models/van.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../sync/device_repository.dart';
import 'audit_repository.dart';
import 'profit_repository.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';
import 'transfer_repository.dart';

/// VANS (app 2.0.7, docs/inventory-design.md §16). NOTHING OF ITS OWN IS
/// STORED: a van is a place of kind `VAN`, loading it is a transfer, its day
/// ends with a transfer back, and what it sold are the invoices that name
/// its place. This class reads those together, and writes the end of the day
/// in one go.
class VanRepository {
  VanRepository(this._db);

  final Database _db;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static DateTime? _at(Object? ms) => ms is int
      ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
      : null;

  // ---- The vans ------------------------------------------------------------

  /// Whether the shop has a van at all: without one, no screen says the word.
  Future<bool> any() async => (await _db.rawQuery(
        "SELECT 1 FROM stock_locations WHERE kind = 'VAN' AND is_active = 1 "
        'LIMIT 1',
      ))
          .isNotEmpty;

  /// EVERY VAN that is in use, with its phone, when that phone was last heard
  /// of, and the transfers that wait at either end.
  Future<List<Van>> vans() async {
    final places = [
      for (final row in await _db.query(
        'stock_locations',
        where: "kind = 'VAN' AND is_active = 1",
        orderBy: 'sort_order, id',
      ))
        StockLocation.fromMap(row),
    ];
    if (places.isEmpty) return const [];
    final phones = <int, ShopDevice>{};
    for (final device in await DeviceRepository(_db).devices()) {
      final place = device.locationId;
      if (place == null || !device.isActive) continue;
      // (The one heard of last, when two phones sell from one van.)
      final other = phones[place];
      if (other == null ||
          (device.lastSeenAt?.isAfter(other.lastSeenAt ?? DateTime(0)) ??
              false)) {
        phones[place] = device;
      }
    }
    final waiting = await TransferRepository(_db).unreceived();
    final out = <Van>[];
    for (final place in places) {
      final phone = phones[place.id];
      final holds = (await _db.rawQuery(
        'SELECT SUM(CASE WHEN qty_thousandths > 0 THEN 1 ELSE 0 END) AS n, '
        'SUM(CASE WHEN qty_thousandths < 0 THEN 1 ELSE 0 END) AS below '
        'FROM stock_levels WHERE location_id = ?',
        [place.id],
      ))
          .first;
      out.add(
        Van(
          place: place,
          deviceNo: phone?.deviceNo,
          deviceName: phone?.name.trim() ?? '',
          lastContactAt: phone?.lastSeenAt,
          pendingUploads: phone?.pendingUploads,
          onTheWay: [
            for (final transfer in waiting)
              if (transfer.toId == place.id) transfer.id,
          ],
          comingBack: [
            for (final transfer in waiting)
              if (transfer.fromId == place.id) transfer.id,
          ],
          products: (holds['n'] as int?) ?? 0,
          belowZero: (holds['below'] as int?) ?? 0,
        ),
      );
    }
    return out;
  }

  /// WHAT THE VAN SOLD AND EARNED in [from] … [to] (end not included), as
  /// this device knows it. [withProfit]: whoever looks may see it.
  Future<VanFigures> figures(
    int vanId, {
    required DateTime from,
    required DateTime to,
    required bool withProfit,
  }) async {
    final range = [_ms(from), _ms(to)];
    final sold = (await _db.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(total_base_minor), 0) AS total '
      'FROM invoices WHERE created_at >= ? AND created_at < ? '
      'AND voided_at IS NULL AND +location_id = ?',
      [...range, vanId],
    ))
        .first;
    final back = (await _db.rawQuery(
      'SELECT COALESCE(SUM(r.refund_base_minor), 0) AS total '
      'FROM invoice_returns r JOIN invoices i ON i.id = r.invoice_id '
      'WHERE r.created_at >= ? AND r.created_at < ? AND i.location_id = ?',
      [...range, vanId],
    ))
        .first;
    // Read product by product through the one index of the ledger, the goods
    // the van knows only.
    final lost = (await _db.rawQuery(
      "SELECT SUM(CASE WHEN m.type = 'WRITE_OFF' THEN 1 ELSE 0 END) AS off, "
      "SUM(CASE WHEN m.type = 'COUNT' AND m.qty_thousandths != 0 "
      'THEN 1 ELSE 0 END) AS missing '
      'FROM stock_levels l CROSS JOIN stock_movements m '
      'ON m.product_id = l.product_id AND m.moved_at >= ? AND m.moved_at < ? '
      'AND m.location_id = l.location_id '
      "AND m.type IN ('WRITE_OFF', 'COUNT') "
      'WHERE l.location_id = ? AND NOT EXISTS (SELECT 1 '
      'FROM stock_movements b WHERE b.reverses_id = m.id)',
      [...range, vanId],
    ))
        .first;
    final profits = ProfitRepository(_db);
    ProfitFigures? profit;
    int? loss;
    if (withProfit) {
      profit = await profits.summary(from: from, to: to, locationId: vanId);
      loss = (await profits.losses(
        [(from: from, to: to)],
        locationId: vanId,
      ))
          .single;
    }
    return VanFigures(
      invoiceCount: sold['n']! as int,
      salesBaseMinor: sold['total']! as int,
      returnsBaseMinor: back['total']! as int,
      profit: profit,
      damagedLines: (lost['off'] as int?) ?? 0,
      missingLines: (lost['missing'] as int?) ?? 0,
      lossBaseMinor: loss,
    );
  }

  // ---- Loading ---------------------------------------------------------------

  /// WHAT THE VAN SOLD in [from] … [to], product by product, less what came
  /// back to it — what a load for the next day starts from. Nothing for a
  /// product of which more came back than was sold.
  Future<List<VanGoods>> soldGoods(
    int vanId, {
    required DateTime from,
    required DateTime to,
  }) async =>
      [
        for (final row in await _db.rawQuery(
          'SELECT p.id, p.name, p.unit_id AS unit, '
          '-SUM(m.qty_thousandths) AS qty '
          'FROM stock_levels l JOIN products p ON p.id = l.product_id '
          'CROSS JOIN stock_movements m '
          'ON m.product_id = l.product_id AND m.moved_at >= ? '
          'AND m.moved_at < ? AND m.location_id = l.location_id '
          "AND m.type IN ('SALE', 'SALE_VOID', 'RETURN') "
          'WHERE l.location_id = ? AND p.is_active = 1 '
          'GROUP BY p.id HAVING qty > 0 ORDER BY qty DESC, p.name_norm, p.id',
          [_ms(from), _ms(to), vanId],
        ))
          VanGoods(
            productId: row['id']! as int,
            name: row['name']! as String,
            unitId: row['unit'] as int?,
            qtyThousandths: row['qty']! as int,
          ),
      ];

  /// The last moment before [before] at which the van sold something; null =
  /// never. ("Yesterday's sales" are the sales of its last day of work: after
  /// a day off, yesterday sold nothing.)
  Future<DateTime?> lastSaleBefore(int vanId, DateTime before) async =>
      _at((await _db.rawQuery(
        'SELECT MAX(created_at) AS at FROM invoices '
        'WHERE location_id = ? AND voided_at IS NULL AND created_at < ?',
        [vanId, _ms(before)],
      ))
          .first['at']);

  /// The goods of the last transfer to the van that was not called back, as
  /// they were sent; empty = it was never loaded.
  Future<List<VanGoods>> lastLoad(int vanId) async {
    final last = await _db.rawQuery(
      'SELECT h.id FROM stock_transfers h WHERE h.to_location_id = ? '
      'AND NOT EXISTS (SELECT 1 FROM transfer_receipts r '
      "WHERE r.transfer_id = h.id AND r.kind = 'CANCELLED') "
      'ORDER BY h.sent_at DESC, h.id DESC LIMIT 1',
      [vanId],
    );
    if (last.isEmpty) return const [];
    return [
      for (final row in await _db.rawQuery(
        'SELECT p.id, p.name, p.unit_id AS unit, '
        'SUM(t.base_qty_thousandths) AS qty '
        'FROM stock_transfer_items t JOIN products p ON p.id = t.product_id '
        'WHERE t.transfer_id = ? AND p.is_active = 1 '
        'GROUP BY p.id ORDER BY MIN(t.sort_order), p.id',
        [last.first['id']],
      ))
        VanGoods(
          productId: row['id']! as int,
          name: row['name']! as String,
          unitId: row['unit'] as int?,
          qtyThousandths: row['qty']! as int,
        ),
    ];
  }

  // ---- The end of the day ------------------------------------------------------

  /// THE GOODS OF THE VAN from [from] to [to]: everything it has, and
  /// everything that moved there meanwhile — what is not 0 now first.
  Future<List<VanDayLine>> day(
    int vanId, {
    required DateTime from,
    required DateTime to,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const [];
    final range = [_ms(from), _ms(to)];
    String sum(String types, String sign) =>
        "COALESCE(SUM(CASE WHEN m.type IN ($types) "
        'THEN $sign m.qty_thousandths ELSE 0 END), 0)';
    final rows = await _db.rawQuery(
      'SELECT p.id, p.name, p.unit_id AS unit, l.qty_thousandths AS qty, '
      'l.counted_at, '
      '${sum("'SALE', 'SALE_VOID', 'RETURN'", '-')} AS sold, '
      '${sum("'TRANSFER_IN'", '')} AS loaded, '
      '${sum("'TRANSFER_OUT'", '-')} AS back, '
      '${sum("'WRITE_OFF', 'REVERSAL'", '-')} AS damaged, '
      'COUNT(m.id) AS n '
      'FROM stock_levels l JOIN products p ON p.id = l.product_id '
      'LEFT JOIN stock_movements m ON m.product_id = l.product_id '
      'AND m.moved_at >= ? AND m.moved_at < ? '
      'AND m.location_id = l.location_id '
      "AND m.type NOT IN ('OPENING', 'COUNT', 'COUNT_FIX', 'COST') "
      'WHERE l.location_id = ? AND ${StockLedger.trackedSql('p')} '
      'GROUP BY l.product_id HAVING l.qty_thousandths != 0 OR n > 0 '
      'ORDER BY l.qty_thousandths = 0, p.name_norm, p.id',
      [...range, vanId],
    );
    return [
      for (final row in rows)
        VanDayLine(
          productId: row['id']! as int,
          name: row['name']! as String,
          unitId: row['unit'] as int?,
          expectedThousandths: row['qty']! as int,
          isCounted: ((row['counted_at'] as int?) ?? -1) >= since,
          soldThousandths: row['sold']! as int,
          loadedThousandths: row['loaded']! as int,
          backThousandths: row['back']! as int,
          damagedThousandths: row['damaged']! as int,
        ),
    ];
  }

  /// THE DAY OF VAN [vanId] ENDS, in ONE transaction: what is damaged is
  /// written off there; what was found is counted (so that what is missing is
  /// a count's difference, named and dated); and what goes back is sent to
  /// [shopId] — where somebody says what really came, also in a shop that
  /// receives in one step (design §16.1). Nothing is guessed: a line that is
  /// as it should be and stays in the van writes nothing.
  ///
  /// Returns the id of the transfer; null when nothing goes back.
  Future<int?> endDay({
    required int vanId,
    required int shopId,
    required List<VanCount> counts,
    String? note,
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        final ledger = await StockRepository.mayWrite(txn);
        // Three things that happened at one moment, dated one after another:
        // written off, then counted, then sent — a count is later worked out
        // again from what was before it.
        var at = ShopClock.now();
        var damaged = 0;
        var missing = 0;
        for (final line in counts) {
          final level = (await txn.query(
            'stock_levels',
            columns: ['qty_thousandths', 'counted_at'],
            where: 'product_id = ? AND location_id = ?',
            whereArgs: [line.productId, vanId],
          ))
              .firstOrNull;
          final counted = (level?['counted_at'] as int?) ?? -1;
          if (_ms(at) <= counted + 1) {
            at = DateTime.fromMillisecondsSinceEpoch(counted + 2, isUtc: true);
          }
        }
        for (final line in counts) {
          final level = (await txn.query(
            'stock_levels',
            columns: ['qty_thousandths', 'counted_at'],
            where: 'product_id = ? AND location_id = ?',
            whereArgs: [line.productId, vanId],
          ))
              .firstOrNull;
          final isCounted =
              ((level?['counted_at'] as int?) ?? -1) >= ledger.sinceMs;
          final now = (level?['qty_thousandths'] as int?) ?? 0;
          if (line.damagedThousandths > 0) {
            damaged++;
            await StockRepository.writeOffIn(
              txn,
              productId: line.productId,
              locationId: vanId,
              qtyThousandths: line.damagedThousandths,
              reason: WriteOffReason.damaged,
              note: note,
              approvedBy: approvedBy,
              at: at,
            );
          }
          if (!isCounted || line.missingThousandths != 0) {
            if (isCounted) missing++;
            // (What moved since the page was read moved all the same.)
            final left = now - line.damagedThousandths - line.missingThousandths;
            await StockRepository.countIn(
              txn,
              productId: line.productId,
              locationId: vanId,
              countedThousandths: left < 0 ? 0 : left,
              note: note,
              at: at.add(const Duration(milliseconds: 1)),
            );
          }
        }
        final back = [
          for (final line in counts)
            if (line.backThousandths > 0)
              TransferDraftLine(
                productId: line.productId,
                productName: line.name,
                qtyThousandths: line.backThousandths,
                baseQtyThousandths: line.backThousandths,
                unitName: line.unitName,
                baseUnitName: line.unitName,
              ),
        ];
        final transfer = back.isEmpty
            ? null
            : await TransferRepository.sendIn(
                txn,
                fromId: vanId,
                toId: shopId,
                lines: back,
                note: note,
                confirm: true,
                at: at.add(const Duration(milliseconds: 2)),
              );
        final van = await txn.query(
          'stock_locations',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [vanId],
        );
        await AuditRepository(txn).log(
          AuditAction.vanDayEnd,
          entityType: 'location',
          entityId: vanId,
          details: {
            'name': van.firstOrNull?['name'],
            'back': back.length,
            'damaged': damaged,
            'missing': missing,
            'note': (note?.trim() ?? '').isEmpty ? null : note!.trim(),
            'approved_by': approvedBy,
          },
        );
        return transfer;
      });
}
