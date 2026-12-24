import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/format/document_number.dart';
import '../../core/money/exchange.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/profit.dart' show returnedShareMinor;
import '../../domain/models/purchase.dart' show unitCostE6;
import '../../domain/models/stock.dart';
import '../../domain/models/transfer.dart' show ReceiptKind;
import '../db/migrations/migration_v17.dart';
import '../db/migrations/migration_v18.dart';
import '../db/sync_schema.dart';
import '../sync/field_copy.dart' show FieldPhone;
import 'average_costs.dart';

/// THE STOCK LEDGER (app 2.0.0, docs/inventory-design.md §2, §5.3, §6.2):
/// the one place that writes `stock_movements`, always inside the
/// transaction of what moves the goods.
///
/// INVENTORY OFF = NOTHING HERE DOES ANYTHING. Whether it is on is the
/// SHOP'S SETTING, read in the same transaction ([switchOf]) — never the
/// device's own licence, or a counter with an old code would sell without
/// taking anything from the stock.
///
/// ONE EVENT, ONE ROW. The id of a movement that can exist only once is
/// CALCULATED from the line it belongs to ([StockIds]): the counter that
/// sold and the main device that fills in for a counter which had not heard
/// of the switch write the same row, and the second write changes nothing.
///
/// NEVER ASKED OF ANOTHER DEVICE, NEVER WAITED FOR: a sale writes its
/// movements and is finished.
class StockLedger {
  StockLedger._(this._db, this._sinceMs);

  final DatabaseExecutor _db;

  /// When inventory was switched on last: a count from before it does not
  /// count any more (sales in between wrote nothing).
  final int _sinceMs;

  int get sinceMs => _sinceMs;

  /// The ledger of a shop that keeps stock; null while inventory is off —
  /// one small read.
  static Future<StockLedger?> open(DatabaseExecutor db) async {
    final since = await switchedOnAt(db);
    return since == null ? null : StockLedger._(db, since);
  }

  /// The ledger TO TAKE BACK a paper with ([receiptUndone]), whether the
  /// shop keeps stock now or not: papers about a transfer that were written
  /// while it did can reach the main device after it was switched off, and
  /// their goods moved (app 2.0.5, chaos 29652).
  static Future<StockLedger> forPapers(DatabaseExecutor db) async =>
      StockLedger._(db, await switchedOnAt(db) ?? 0);

  /// When the shop switched inventory on (epoch ms); null = it is off.
  static Future<int?> switchedOnAt(DatabaseExecutor db) async {
    final rows = await db.query(
      'settings',
      columns: ['key', 'value'],
      where: 'key IN (?, ?)',
      whereArgs: const [
        SettingsKeys.inventoryEnabled,
        SettingsKeys.inventorySince,
      ],
    );
    final stored = {
      for (final row in rows) row['key']! as String: row['value'] as String?,
    };
    if (stored[SettingsKeys.inventoryEnabled] != '1') return null;
    return int.tryParse(stored[SettingsKeys.inventorySince] ?? '') ?? 0;
  }

  /// "This product is counted": goods, unless it says otherwise — a service
  /// only when it says so — and never what is sold from card codes (its
  /// stock is the codes). [p] = the alias of `products`.
  static String trackedSql(String p) =>
      "($p.sold_from_code_stock = 0 AND COALESCE($p.track_stock, "
      "CASE $p.kind WHEN 'GOODS' THEN 1 ELSE 0 END) = 1)";

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  /// The shop itself: where a device without a place of its own sells from.
  static const String shopLocationSql =
      "(SELECT l.id FROM stock_locations l WHERE l.kind = 'SHOP' "
      'ORDER BY l.is_active DESC, l.id LIMIT 1)';

  /// "On the way" (app 2.0.2): one per shop, hidden — where a transfer's
  /// goods are between sending and receiving.
  static const String transitLocationSql =
      "(SELECT l.id FROM stock_locations l WHERE l.kind = 'TRANSIT' "
      'ORDER BY l.id LIMIT 1)';

  /// Whether the shop has several places: its own switch (app 2.0.2), read
  /// in the statement — never the licence of the device.
  static const String severalPlacesSql =
      "EXISTS (SELECT 1 FROM settings s WHERE s.key = "
      "'${SettingsKeys.multiLocationEnabled}' AND s.value = '1')";

  /// The place of device [deviceSql] (an SQL expression): its own while the
  /// shop has several places and that place is switched on; else the shop.
  static String placeOfSql(String deviceSql) =>
      'COALESCE((SELECT d.location_id FROM devices d '
      'JOIN stock_locations k ON k.id = d.location_id '
      "WHERE d.device_no = $deviceSql AND k.is_active = 1 "
      "AND k.kind != 'TRANSIT' AND $severalPlacesSql), $shopLocationSql)";

  /// Where device [deviceNo] (this one by default) sells from; null = the
  /// location has not arrived yet. WITH ONE PLACE (several places off) the
  /// shop, whatever a device was once given.
  Future<int?> sellsFrom({int? deviceNo}) async {
    final rows = await _db.rawQuery(
      'SELECT ${placeOfSql('${deviceNo ?? SyncSchema.deviceNoSql}')} AS id',
    );
    return rows.first['id'] as int?;
  }

  /// Whether the shop has several places (its switch).
  static Future<bool> severalPlaces(DatabaseExecutor db) async =>
      (await db.rawQuery('SELECT $severalPlacesSql AS on_')).first['on_'] ==
      1;

  // ---- What the papers move ------------------------------------------------

  /// THE GOODS OF A SALE LEAVE [locationId]. Called once its lines are
  /// written ([invoiceId]); a line whose movement is there already is left
  /// alone. The movement carries the date of the sale.
  ///
  /// [onlyLine]: the uuid of the one line to look at.
  Future<Set<StockKey>> sold(
    int invoiceId, {
    required int locationId,
    Uint8List? onlyLine,
  }) async {
    final lines = await _db.rawQuery(
      'SELECT t.uuid, t.product_id, t.qty_thousandths, t.base_qty_thousandths, '
      't.base_unit_name, t.unit_name, t.cost_base_minor, '
      'COALESCE(t.location_id, ?) AS location_id, '
      'i.created_at, i.invoice_no, i.series_no, i.series_prefix '
      'FROM invoice_items t JOIN invoices i ON i.id = t.invoice_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE t.invoice_id = ? AND ${trackedSql('p')} '
      '${onlyLine == null ? '' : 'AND t.uuid = ? '}'
      'ORDER BY t.sort_order, t.id',
      [locationId, invoiceId, ?onlyLine],
    );
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = _baseQty(line);
      if (qty <= 0) continue;
      final value = line['cost_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(line['uuid'], StockIds.sale),
        'type': StockMovementType.sale.db,
        'moved_at': line['created_at'],
        'location_id': line['location_id'],
        'product_id': line['product_id'],
        'qty_thousandths': -qty,
        'base_unit_name': line['base_unit_name'] ?? line['unit_name'],
        'value_base_minor': value == null ? null : -value,
        'doc_no': _docNo(line, 'invoice_no'),
        'invoice_id': invoiceId,
      });
      if (key != null) moved.add(key);
    }
    return moved;
  }

  /// A SALE WAS VOIDED: it never happened. Every movement of the sale that
  /// is not cancelled yet gets its exact opposite, with the DATE OF THE
  /// SALE — a count in between already saw the goods on the shelf, and the
  /// rule of [settle] keeps it right.
  Future<Set<StockKey>> voided(int invoiceId) async {
    final sales = await _db.query(
      'stock_movements',
      where: 'invoice_id = ? AND type = ?',
      whereArgs: [invoiceId, StockMovementType.sale.db],
      orderBy: 'id',
    );
    final moved = <StockKey>{};
    for (final sale in sales) {
      final value = sale['value_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(sale['uuid'], StockIds.cancelled),
        'type': StockMovementType.saleVoid.db,
        'moved_at': sale['moved_at'],
        'location_id': sale['location_id'],
        'product_id': sale['product_id'],
        'qty_thousandths': -(sale['qty_thousandths']! as int),
        'base_unit_name': sale['base_unit_name'],
        'value_base_minor': value == null ? null : -value,
        'doc_no': sale['doc_no'],
        'invoice_id': invoiceId,
      });
      if (key != null) moved.add(key);
    }
    return moved;
  }

  /// Where the goods of each line of an invoice go when they are brought
  /// back — where they had been sold from: line id → place. On a
  /// distributor's phone (app 2.0.7) that is its van: there they are,
  /// wherever they had been sold.
  Future<Map<int, int>> placesOf(int invoiceId) async {
    final here = await sellsFrom();
    final field = await FieldPhone.isOne(_db);
    return {
      for (final row in await _db.rawQuery(
        'SELECT t.id, ${field ? '?' : 'COALESCE(t.location_id, i.location_id, ?)'} '
        'AS place FROM invoice_items t JOIN invoices i ON i.id = t.invoice_id '
        'WHERE t.invoice_id = ?',
        [here, invoiceId],
      ))
        if (row['place'] case final int place) row['id']! as int: place,
    };
  }

  /// THE GOODS OF A RETURN CAME BACK, today, to [locationId] — or to where
  /// each line had been sold from. [damaged] = the sold lines (ids of
  /// `invoice_items`) whose goods go into the bin: they come back and are
  /// written off, so that the loss is seen.
  Future<Set<StockKey>> returned(
    int returnId, {
    int? locationId,
    Set<int> damaged = const {},
    String? note,
  }) async {
    final fallback = await sellsFrom();
    // On a distributor's phone (app 2.0.7) the goods are in the van,
    // wherever they had been sold from.
    if (locationId == null && await FieldPhone.isOne(_db)) {
      locationId = fallback;
    }
    final lines = await _db.rawQuery(
      'SELECT t.id, t.uuid, t.product_id, t.invoice_item_id, '
      't.qty_thousandths, t.base_qty_thousandths, t.base_unit_name, '
      't.unit_name, t.cost_base_minor, t.location_id AS own, '
      'COALESCE(t.location_id, ?, s.location_id, i.location_id, ?) '
      'AS location_id, '
      'r.created_at, r.return_no, r.series_no, r.series_prefix '
      'FROM invoice_return_items t JOIN invoice_returns r ON r.id = t.return_id '
      'LEFT JOIN invoice_items s ON s.id = t.invoice_item_id '
      'LEFT JOIN invoices i ON i.id = r.invoice_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE t.return_id = ? AND ${trackedSql('p')} '
      'ORDER BY t.sort_order, t.id',
      [locationId, fallback, returnId],
    );
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = _baseQty(line);
      if (qty <= 0 || line['location_id'] == null) continue;
      final value = line['cost_base_minor'] as int?;
      // Where they went stays on the line: what says "this return has
      // moved its goods" ([complete]).
      if (line['own'] == null) {
        await _db.update(
          'invoice_return_items',
          {'location_id': line['location_id']},
          where: 'id = ?',
          whereArgs: [line['id']],
        );
      }
      final back = {
        'moved_at': line['created_at'],
        'location_id': line['location_id'],
        'product_id': line['product_id'],
        'base_unit_name': line['base_unit_name'] ?? line['unit_name'],
        'doc_no': _docNo(line, 'return_no'),
        'return_id': returnId,
      };
      final key = await _write({
        ...back,
        'uuid': StockIds.of(line['uuid'], StockIds.back),
        'type': StockMovementType.customerReturn.db,
        'qty_thousandths': qty,
        'value_base_minor': value,
      });
      if (key != null) moved.add(key);
      if (damaged.contains(line['invoice_item_id'])) {
        await _write({
          ...back,
          'uuid': StockIds.of(line['uuid'], StockIds.damaged),
          'type': StockMovementType.writeOff.db,
          'qty_thousandths': -qty,
          'value_base_minor': value == null ? null : -value,
          'reason': WriteOffReason.damaged.db,
          'note': note,
        });
      }
    }
    return moved;
  }

  /// THE SOLD LINE [saleLine] HAS ITS PRODUCT AGAIN (`ProductRevival`, on
  /// the main device): what it moved — and what came back of it, and went
  /// into the bin — is the product's now.
  static Future<void> relinked(
    DatabaseExecutor db, {
    required int productId,
    required Uint8List saleLine,
  }) async {
    final sale = StockIds.of(saleLine, StockIds.sale);
    final ids = [sale, StockIds.of(sale, StockIds.cancelled)];
    for (final row in await db.rawQuery(
      'SELECT r.uuid FROM invoice_return_items r JOIN invoice_items i '
      'ON i.id = r.invoice_item_id WHERE i.uuid = ?',
      [saleLine],
    )) {
      ids
        ..add(StockIds.of(row['uuid'], StockIds.back))
        ..add(StockIds.of(row['uuid'], StockIds.damaged));
    }
    final marks = List.filled(ids.length, '?').join(', ');
    await db.rawUpdate(
      'UPDATE stock_movements SET product_id = ? '
      'WHERE product_id IS NULL AND uuid IN ($marks)',
      [productId, ...ids],
    );
    final ledger = await open(db);
    if (ledger == null) return;
    // A sale this device wrote the movements of (the counter had not heard
    // of the switch) while the line had no product: it has none yet.
    final papers = await db.rawQuery(
      'SELECT i.id, i.location_id, i.voided_at FROM invoice_items t '
      'JOIN invoices i ON i.id = t.invoice_id '
      'WHERE t.uuid = ? AND i.location_id IS NOT NULL',
      [saleLine],
    );
    if (papers.isNotEmpty) {
      final id = papers.first['id']! as int;
      await ledger.sold(
        id,
        locationId: papers.first['location_id']! as int,
        onlyLine: saleLine,
      );
      if (papers.first['voided_at'] != null) await ledger.voided(id);
    }
    await ledger.settleAsMain([
      for (final row in await db.rawQuery(
        'SELECT DISTINCT location_id FROM stock_movements '
        'WHERE uuid IN ($marks) AND location_id IS NOT NULL',
        ids,
      ))
        StockKey(productId, row['location_id']! as int),
    ]);
  }

  // ---- Purchases (app 2.0.1) -----------------------------------------------

  /// THE GOODS OF A PURCHASE CAME IN, to its place, with its date — also the
  /// free ones. Each movement keeps what ONE BASE UNIT COST in the product's
  /// cost currency (the purchase's rate, and that currency's today: from
  /// here on it is the same on every device), and what the line was worth in
  /// the base currency. A line whose price is missing brings goods and no
  /// cost. Services, and products sold from card codes, move nothing.
  Future<Set<StockKey>> purchased(int purchaseId) async {
    final lines = await _db.rawQuery(
      'SELECT t.id, t.uuid, t.product_id, t.base_qty_thousandths AS qty, '
      't.base_unit_name, t.cost_total_minor, h.purchased_at, h.location_id, '
      'h.purchase_no, h.series_no, h.series_prefix, h.currency_code, '
      'h.base_currency_code, h.rate_num, h.rate_den, '
      'p.cost_minor, p.cost_currency_code, c.average_e6, '
      'c.cost_currency_code AS average_currency '
      'FROM purchase_items t JOIN purchases h ON h.id = t.purchase_id '
      'JOIN products p ON p.id = t.product_id '
      'LEFT JOIN stock_costs c ON c.product_id = p.id '
      'WHERE t.purchase_id = ? AND ${trackedSql('p')} '
      'ORDER BY t.sort_order, t.id',
      [purchaseId],
    );
    if (lines.isEmpty) return const {};
    final currencies = {
      for (final row in await _db.query('currencies'))
        row['code']! as String: row,
    };
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = line['qty']! as int;
      if (qty <= 0) continue;
      final productId = line['product_id']! as int;
      final at = line['purchased_at']! as int;
      final code = line['currency_code']! as String;
      final base = line['base_currency_code']! as String;
      final rate = RateFraction(
        line['rate_num']! as int,
        line['rate_den']! as int,
      );
      int decimals(String code) =>
          (currencies[code]?['decimal_places'] as int?) ?? 0;
      final total = line['cost_total_minor'] as int?;
      // The currency the cost is kept in: the average's, the product's, and
      // for a product without one that of its first purchase.
      var costCode = (line['average_e6'] == null
              ? line['cost_minor'] == null
                  ? null
                  : line['cost_currency_code']
              : line['average_currency']) as String? ??
          (line['cost_currency_code'] as String?) ??
          code;
      var costRate = RateFraction.one;
      if (costCode == code) {
        costRate = rate;
      } else if (costCode != base) {
        final row = currencies[costCode];
        if (row == null || row['rate_updated_at'] == null) {
          // No rate to convert with: kept as it was paid.
          costCode = code;
          costRate = rate;
        } else {
          costRate = RateFraction(
            row['rate_num']! as int,
            row['rate_den']! as int,
          );
        }
      }
      final unit = total == null
          ? null
          : unitCostE6(
              costTotalMinor: total,
              baseThousandths: qty,
              purchaseDecimals: decimals(code),
              purchaseRate: rate,
              costDecimals: decimals(costCode),
              costRate: costRate,
            );
      final step = await AverageCosts.stepBefore(_db, productId, at);
      final key = await _write({
        'uuid': StockIds.of(line['uuid'], StockIds.purchase),
        'type': StockMovementType.purchase.db,
        'moved_at': at,
        'location_id': line['location_id'],
        'product_id': productId,
        'qty_thousandths': qty,
        'base_unit_name': line['base_unit_name'],
        'unit_cost_e6': unit,
        'cost_currency_code': unit == null ? null : costCode,
        'value_base_minor': total == null
            ? null
            : toBaseMinor(
                amountMinor: total,
                fromDecimals: decimals(code),
                fromRate: rate,
                baseDecimals: decimals(base),
              ),
        'doc_no': _docNo(line, 'purchase_no'),
        'purchase_item_id': line['id'],
        // (Whether it counts for the average depends on it.)
        'created_at': _ms(ShopClock.now()),
      });
      if (key == null) continue;
      moved.add(key);
      if (step == null) {
        await AverageCosts.refresh(_db, productId: productId);
      } else {
        await AverageCosts.stepAfter(
          _db,
          productId,
          step,
          qtyThousandths: qty,
          unitCostE6: unit,
          currencyCode: costCode,
        );
      }
    }
    return moved;
  }

  /// A PURCHASE WAS VOIDED: it was never there. The exact opposite of each
  /// of its movements, with the date of the purchase; the average is worked
  /// out without it.
  Future<Set<StockKey>> purchaseVoided(int purchaseId) async {
    final rows = await _db.rawQuery(
      'SELECT m.* FROM stock_movements m '
      'JOIN purchase_items t ON t.id = m.purchase_item_id '
      "WHERE t.purchase_id = ? AND m.type = 'PURCHASE' ORDER BY m.id",
      [purchaseId],
    );
    final moved = <StockKey>{};
    for (final row in rows) {
      final value = row['value_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(row['uuid'], StockIds.cancelled),
        'type': StockMovementType.purchaseVoid.db,
        'moved_at': row['moved_at'],
        'location_id': row['location_id'],
        'product_id': row['product_id'],
        'qty_thousandths': -(row['qty_thousandths']! as int),
        'base_unit_name': row['base_unit_name'],
        'unit_cost_e6': row['unit_cost_e6'],
        'cost_currency_code': row['cost_currency_code'],
        'value_base_minor': value == null ? null : -value,
        'doc_no': row['doc_no'],
        'purchase_item_id': row['purchase_item_id'],
      });
      if (key == null) continue;
      moved.add(key);
      await AverageCosts.refresh(_db, productId: key.productId);
    }
    return moved;
  }

  /// GOODS WENT BACK TO THE SUPPLIER, today, from the place of the return:
  /// for the average their purchase was that much smaller. Only what the
  /// purchase had brought into the stock leaves it.
  Future<Set<StockKey>> purchaseReturned(int purchaseReturnId) async {
    final lines = await _db.rawQuery(
      'SELECT t.id, t.uuid, t.product_id, t.base_unit_name, '
      't.base_qty_thousandths AS qty, r.returned_at, r.location_id, '
      'r.return_no, r.series_no, r.series_prefix, m.qty_thousandths AS came, '
      'm.value_base_minor, m.unit_cost_e6, m.cost_currency_code, '
      '(SELECT COALESCE(SUM(b.base_qty_thousandths), 0) '
      'FROM purchase_return_items b '
      'WHERE b.purchase_item_id = t.purchase_item_id AND b.id < t.id) '
      'AS before_qty FROM purchase_return_items t '
      'JOIN purchase_returns r ON r.id = t.purchase_return_id '
      'JOIN stock_movements m ON m.purchase_item_id = t.purchase_item_id '
      "AND m.type = 'PURCHASE' "
      'WHERE t.purchase_return_id = ? ORDER BY t.sort_order, t.id',
      [purchaseReturnId],
    );
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = line['qty']! as int;
      if (qty <= 0) continue;
      final value = line['value_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(line['uuid'], StockIds.sentBack),
        'type': StockMovementType.purchaseReturn.db,
        'moved_at': line['returned_at'],
        'location_id': line['location_id'],
        'product_id': line['product_id'],
        'qty_thousandths': -qty,
        'base_unit_name': line['base_unit_name'],
        'unit_cost_e6': line['unit_cost_e6'],
        'cost_currency_code': line['cost_currency_code'],
        'value_base_minor': value == null
            ? null
            : -returnedShareMinor(
                totalMinor: value,
                soldQty: line['came']! as int,
                returnedBefore: line['before_qty']! as int,
                returning: qty,
              ),
        'doc_no': _docNo(line, 'return_no'),
        'purchase_return_item_id': line['id'],
      });
      if (key == null) continue;
      moved.add(key);
      await AverageCosts.refresh(_db, productId: key.productId);
    }
    return moved;
  }

  /// GOODS WENT BACK from a purchase that was voided without waiting for the
  /// rest of it (app 2.0.4): of such a purchase nothing stays, this neither.
  Future<Set<StockKey>> purchaseReturnsUndone(int purchaseId) async {
    final rows = await _db.rawQuery(
      'SELECT m.* FROM stock_movements m '
      'JOIN purchase_return_items b ON b.id = m.purchase_return_item_id '
      'JOIN purchase_returns r ON r.id = b.purchase_return_id '
      "WHERE r.purchase_id = ? AND m.type = 'PURCHASE_RETURN' ORDER BY m.id",
      [purchaseId],
    );
    final moved = <StockKey>{};
    for (final row in rows) {
      final value = row['value_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(row['uuid'], StockIds.cancelled),
        'type': StockMovementType.reversal.db,
        'moved_at': row['moved_at'],
        'location_id': row['location_id'],
        'product_id': row['product_id'],
        'qty_thousandths': -(row['qty_thousandths']! as int),
        'base_unit_name': row['base_unit_name'],
        'value_base_minor': value == null ? null : -value,
        'doc_no': row['doc_no'],
        'purchase_return_item_id': row['purchase_return_item_id'],
        'reverses_id': row['id'],
      });
      if (key != null) moved.add(key);
    }
    return moved;
  }

  /// "CORRECT THE COST": from now on one base unit of [productId] costs
  /// [costE6] (millionths of a minor unit of [currencyCode]) — the average
  /// starts again from there. Moves nothing. Returns the id of the entry.
  static Future<int> setCost(
    DatabaseExecutor db, {
    required int productId,
    required int costE6,
    required String currencyCode,
    String? note,
    DateTime? at,
  }) async {
    if (costE6 < 0) throw ArgumentError.value(costE6, 'costE6');
    final now = _ms(at ?? ShopClock.now());
    var when = now;
    // "From now on" is the last word, whatever a clock said before.
    final last = await db.rawQuery(
      'SELECT MAX(moved_at) AS at FROM stock_movements WHERE product_id = ? '
      "AND type IN ('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')",
      [productId],
    );
    final newest = last.first['at'] as int?;
    if (newest != null && when <= newest) when = newest + 1;
    final id = await db.insert('stock_movements', {
      'type': StockMovementType.cost.db,
      'moved_at': when,
      'product_id': productId,
      'qty_thousandths': 0,
      'unit_cost_e6': costE6,
      'cost_currency_code': currencyCode,
      'note': _blankToNull(note),
      'created_at': now,
    });
    await AverageCosts.refresh(db, productId: productId);
    return id;
  }

  // ---- What a person does --------------------------------------------------

  /// "I COUNTED [countedThousandths]." Takes effect at once; the first one
  /// of a product at a location is its opening stock. [expiresAt]: the date
  /// on the packages (app 2.0.6), of [datedThousandths] of them (null = of
  /// all). Returns the id of the movement.
  Future<int> count({
    required int productId,
    required int locationId,
    required int countedThousandths,
    DateTime? at,
    String? note,
    int? stocktakeId,
    DateTime? expiresAt,
    int? datedThousandths,
  }) async {
    final product = await _product(productId);
    final known = await _level(productId, locationId);
    var when = _ms(at ?? ShopClock.now());
    // "I counted it now" is the latest count, whatever the clock says: one
    // that had run ahead would make an older count win (§6.2).
    final before = known?.countedAt ?? -1;
    if (at == null && when <= before) when = before + 1;
    // What there was before an archived year ended is not known any more: a
    // count from then counts from its end.
    if (at != null) {
      final cut = await cutMs(_db);
      if (when < cut) when = cut;
    }
    final first = (known?.countedAt ?? -1) < _sinceMs;
    final difference =
        countedThousandths - await _sumUpTo(productId, locationId, when);
    final id = await _db.insert('stock_movements', {
      'type': first
          ? StockMovementType.opening.db
          : StockMovementType.count.db,
      'moved_at': when,
      'location_id': locationId,
      'product_id': productId,
      'qty_thousandths': difference,
      'base_unit_name': product.unitName,
      'counted_thousandths': countedThousandths,
      'value_base_minor': await valueOf(productId, difference),
      'note': _blankToNull(note),
      'stocktake_id': stocktakeId,
      'expires_at': expiresAt == null ? null : _ms(expiresAt),
      'dated_thousandths': expiresAt == null ? null : datedThousandths,
    });
    return id;
  }

  /// A COUNT NEVER HAPPENED (app 2.0.6, the undo of an import): the opposite
  /// of what it changed — and of what the main device corrected about it
  /// since (`COUNT_FIX`, dated like it) —, dated like the count. The product
  /// is then counted as it was before: by the count before this one, or not
  /// at all; a count made SINCE stays right ([settle]). Main device only.
  /// Null when it is no count, or was taken back before.
  Future<StockKey?> uncount(int movementId) async {
    final rows = await _db.query(
      'stock_movements',
      where: "id = ? AND type IN ('OPENING', 'COUNT')",
      whereArgs: [movementId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final gone = rows.first;
    final fixes = (await _db.rawQuery(
      'SELECT COALESCE(SUM(qty_thousandths), 0) AS qty, '
      'COALESCE(SUM(value_base_minor), 0) AS value FROM stock_movements '
      "WHERE product_id = ? AND moved_at = ? AND location_id = ? "
      "AND type = 'COUNT_FIX'",
      [gone['product_id'], gone['moved_at'], gone['location_id']],
    ))
        .first;
    final value = gone['value_base_minor'] as int?;
    final key = await _write({
      'uuid': StockIds.of(gone['uuid'], StockIds.cancelled),
      'type': StockMovementType.reversal.db,
      'moved_at': gone['moved_at'],
      'location_id': gone['location_id'],
      'product_id': gone['product_id'],
      'qty_thousandths':
          -(gone['qty_thousandths']! as int) - (fixes['qty']! as int),
      'base_unit_name': gone['base_unit_name'],
      'value_base_minor':
          value == null ? null : -value - (fixes['value']! as int),
      'reverses_id': movementId,
    });
    if (key == null) return null;
    await settleAsMain({key});
    return key;
  }

  /// [qtyThousandths] (more than 0) of a product are gone. Returns the id
  /// of the movement.
  Future<int> writeOff({
    required int productId,
    required int locationId,
    required int qtyThousandths,
    required WriteOffReason reason,
    String? note,
    DateTime? at,
  }) async {
    if (qtyThousandths <= 0) {
      throw ArgumentError.value(qtyThousandths, 'qtyThousandths');
    }
    final product = await _product(productId);
    final value = await valueOf(productId, qtyThousandths);
    return _db.insert('stock_movements', {
      'type': StockMovementType.writeOff.db,
      'moved_at': _ms(at ?? ShopClock.now()),
      'location_id': locationId,
      'product_id': productId,
      'qty_thousandths': -qtyThousandths,
      'base_unit_name': product.unitName,
      'value_base_minor': value == null ? null : -value,
      'reason': reason.db,
      'note': _blankToNull(note),
    });
  }

  /// A write-off was a mistake: its opposite, dated like it — so that a
  /// count made since stays right ([settle]). False when it is no write-off,
  /// or was cancelled before.
  Future<bool> cancelWriteOff(int movementId) async {
    final rows = await _db.query(
      'stock_movements',
      where: 'id = ? AND type = ?',
      whereArgs: [movementId, StockMovementType.writeOff.db],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final gone = rows.first;
    final value = gone['value_base_minor'] as int?;
    final key = await _write({
      'uuid': StockIds.of(gone['uuid'], StockIds.cancelled),
      'type': StockMovementType.reversal.db,
      'moved_at': gone['moved_at'],
      'location_id': gone['location_id'],
      'product_id': gone['product_id'],
      'qty_thousandths': -(gone['qty_thousandths']! as int),
      'base_unit_name': gone['base_unit_name'],
      'value_base_minor': value == null ? null : -value,
      'reason': gone['reason'],
      'reverses_id': movementId,
    });
    if (key == null) return false;
    await settleAsMain({key});
    return true;
  }

  /// "MERGE DUPLICATES": the stock of [fromId] goes to [toId], at every
  /// location. Where the kept product was counted and the other was not,
  /// only what the other moved SINCE that count goes over — the count saw
  /// the shelf as it was.
  Future<void> merged({required int fromId, required int toId}) async {
    final now = _ms(ShopClock.now());
    final levels = await _db.query(
      'stock_levels',
      where: 'product_id = ?',
      whereArgs: [fromId],
      orderBy: 'location_id',
    );
    if (levels.isEmpty) return;
    final from = await _product(fromId);
    final to = await _product(toId);
    for (final level in levels) {
      final locationId = level['location_id']! as int;
      final whole = level['qty_thousandths']! as int;
      final mine = (level['counted_at'] as int?) ?? -1;
      final kept = (await _level(toId, locationId))?.countedAt ?? -1;
      final part = kept >= _sinceMs && mine < _sinceMs
          ? whole - await _sumUpTo(fromId, locationId, kept)
          : whole;
      Future<void> move(int product, String? unit, int qty) async {
        if (qty == 0) return;
        await _db.insert('stock_movements', {
          'type': StockMovementType.merge.db,
          'moved_at': now,
          'location_id': locationId,
          'product_id': product,
          'qty_thousandths': qty,
          'base_unit_name': unit,
          'value_base_minor': await valueOf(product, qty),
        });
      }

      await move(fromId, from.unitName, -whole);
      await move(toId, to.unitName, part);
    }
  }

  // ---- Transfers (app 2.0.2, design §10) ----------------------------------

  /// A TRANSFER WAS SENT: its goods leave the sender and are "on the way" —
  /// or, to a place that receives without confirmation, are there at once.
  /// Every movement carries its line (`transfer_item_id`) and the date of
  /// the paper. A transfer never changes a cost: the value is what the goods
  /// are worth now, on both sides.
  Future<Set<StockKey>> transferSent(int transferId) async {
    final lines = await _db.rawQuery(
      'SELECT t.id, t.uuid, t.product_id, t.base_qty_thousandths AS qty, '
      't.base_unit_name, h.from_location_id, h.to_location_id, '
      'h.needs_receipt, h.sent_at, h.transfer_no, h.series_no, '
      'h.series_prefix, $transitLocationSql AS transit '
      'FROM stock_transfer_items t JOIN stock_transfers h '
      'ON h.id = t.transfer_id JOIN products p ON p.id = t.product_id '
      'WHERE t.transfer_id = ? AND ${trackedSql('p')} '
      'ORDER BY t.sort_order, t.id',
      [transferId],
    );
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = line['qty']! as int;
      final there = line['needs_receipt'] == 1
          ? line['transit'] as int?
          : line['to_location_id'] as int?;
      if (qty <= 0 || there == null) continue;
      final productId = line['product_id']! as int;
      final value = await valueOf(productId, qty);
      final common = {
        'moved_at': line['sent_at'],
        'product_id': productId,
        'base_unit_name': line['base_unit_name'],
        'doc_no': _docNo(line, 'transfer_no'),
        'transfer_item_id': line['id'],
      };
      for (final key in [
        await _write({
          ...common,
          'uuid': StockIds.of(line['uuid'], StockIds.transferOut),
          'type': StockMovementType.transferOut.db,
          'location_id': line['from_location_id'],
          'qty_thousandths': -qty,
          'value_base_minor': value == null ? null : -value,
        }),
        await _write({
          ...common,
          'uuid': StockIds.of(line['uuid'], StockIds.transferIn),
          'type': StockMovementType.transferIn.db,
          'location_id': there,
          'qty_thousandths': qty,
          'value_base_minor': value,
        }),
      ]) {
        if (key != null) moved.add(key);
      }
    }
    return moved;
  }

  /// WHAT IS STILL ON THE WAY of each line of a transfer: what its
  /// movements (and those of the papers about it) left at "on the way" —
  /// line id → quantity in base units.
  static Future<Map<int, int>> onTheWay(
    DatabaseExecutor db,
    int transferId,
  ) async =>
      {
        for (final row in await db.rawQuery(
          'SELECT t.id, (SELECT COALESCE(SUM(m.qty_thousandths), 0) '
          'FROM stock_movements m WHERE m.location_id = '
          '$transitLocationSql AND (m.transfer_item_id = t.id '
          'OR m.receipt_item_id IN (SELECT ri.id FROM transfer_receipt_items '
          'ri WHERE ri.transfer_item_id = t.id))) AS n '
          'FROM stock_transfer_items t WHERE t.transfer_id = ?',
          [transferId],
        ))
          row['id']! as int: row['n']! as int,
      };

  /// A PAPER ABOUT A TRANSFER WAS WRITTEN ([receiptId]): the goods go where
  /// it says, with its date. What is still on the way is read from the
  /// movements this device has.
  ///
  /// - RECEIVED: what came is in; it leaves "on the way" up to what was on
  ///   the way, and more than that leaves the SENDER (they sent more than
  ///   they wrote).
  /// - LATER: from "on the way" in. RETURNED, CANCELLED: from "on the way"
  ///   back to the sender. LOST: written off on the way.
  Future<Set<StockKey>> receiptWritten(int receiptId) async {
    final lines = await _db.rawQuery(
      'SELECT ri.id, ri.uuid, ri.transfer_item_id, ri.base_qty_thousandths '
      'AS qty, ri.base_unit_name, t.product_id, r.kind, r.received_at, '
      'r.receipt_no, r.series_no, r.series_prefix, h.id AS transfer_id, '
      'h.from_location_id, h.to_location_id, '
      '$transitLocationSql AS transit '
      'FROM transfer_receipt_items ri '
      'JOIN transfer_receipts r ON r.id = ri.receipt_id '
      'JOIN stock_transfer_items t ON t.id = ri.transfer_item_id '
      'JOIN stock_transfers h ON h.id = t.transfer_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE ri.receipt_id = ? AND ${trackedSql('p')} '
      'ORDER BY ri.sort_order, ri.id',
      [receiptId],
    );
    if (lines.isEmpty) return const {};
    final way = await onTheWay(_db, lines.first['transfer_id']! as int);
    final moved = <StockKey>{};
    for (final line in lines) {
      final qty = line['qty']! as int;
      final transit = line['transit'] as int?;
      if (qty <= 0 || transit == null) continue;
      final productId = line['product_id']! as int;
      final kind = ReceiptKind.fromDb(line['kind']);
      final common = {
        'moved_at': line['received_at'],
        'product_id': productId,
        'base_unit_name': line['base_unit_name'],
        'doc_no': _docNo(line, 'receipt_no'),
        'receipt_item_id': line['id'],
      };
      Future<void> move(String what, String type, int location, int q) async {
        if (q == 0) return;
        final value = await valueOf(productId, q);
        final key = await _write({
          ...common,
          'uuid': StockIds.of(line['uuid'], what),
          'type': type,
          'location_id': location,
          'qty_thousandths': q,
          'value_base_minor': value,
          if (type == StockMovementType.writeOff.db)
            'reason': WriteOffReason.lost.db,
        });
        if (key != null) moved.add(key);
      }

      final from = line['from_location_id']! as int;
      final to = line['to_location_id']! as int;
      final waiting = way[line['transfer_item_id']] ?? 0;
      switch (kind) {
        case ReceiptKind.received:
          await move(StockIds.receiptIn, StockMovementType.transferIn.db, to,
              qty);
          // (What left "on the way" already, when only a part of this paper
          // was written: `TransferRules.completeAll`.)
          final gone = Sqflite.firstIntValue(
            await _db.rawQuery(
              'SELECT -qty_thousandths FROM stock_movements WHERE uuid = ?',
              [StockIds.of(line['uuid'], StockIds.receiptTransit)],
            ),
          );
          final taken =
              gone ?? (qty < waiting ? qty : (waiting > 0 ? waiting : 0));
          await move(StockIds.receiptTransit,
              StockMovementType.transferOut.db, transit, -taken);
          await move(StockIds.receiptExtra, StockMovementType.transferOut.db,
              from, -(qty - taken));
        case ReceiptKind.later:
          await move(StockIds.receiptIn, StockMovementType.transferIn.db, to,
              qty);
          await move(StockIds.receiptTransit,
              StockMovementType.transferOut.db, transit, -qty);
        case ReceiptKind.returned || ReceiptKind.cancelled:
          await move(StockIds.receiptTransit,
              StockMovementType.transferOut.db, transit, -qty);
          await move(StockIds.receiptBack, StockMovementType.transferIn.db,
              from, qty);
        case ReceiptKind.lost:
          await move(StockIds.receiptLost, StockMovementType.writeOff.db,
              transit, -qty);
      }
    }
    return moved;
  }

  /// THE MAIN DEVICE TAKES A PAPER ABOUT A TRANSFER BACK (another one had
  /// said the first word, or it said more than was on the way): the exact
  /// opposite of each of its movements, dated like it — so that a count made
  /// since stays right ([settle]). Can run any number of times.
  Future<Set<StockKey>> receiptUndone(int receiptId) async {
    final rows = await _db.rawQuery(
      'SELECT m.* FROM stock_movements m '
      'JOIN transfer_receipt_items ri ON ri.id = m.receipt_item_id '
      "WHERE ri.receipt_id = ? AND m.type != 'REVERSAL' ORDER BY m.id",
      [receiptId],
    );
    final moved = <StockKey>{};
    for (final row in rows) {
      final value = row['value_base_minor'] as int?;
      final key = await _write({
        'uuid': StockIds.of(row['uuid'], StockIds.cancelled),
        'type': StockMovementType.reversal.db,
        'moved_at': row['moved_at'],
        'location_id': row['location_id'],
        'product_id': row['product_id'],
        'qty_thousandths': -(row['qty_thousandths']! as int),
        'base_unit_name': row['base_unit_name'],
        'value_base_minor': value == null ? null : -value,
        'reason': row['reason'],
        'doc_no': row['doc_no'],
        'receipt_item_id': row['receipt_item_id'],
        'reverses_id': row['id'],
      });
      if (key != null) moved.add(key);
    }
    return moved;
  }

  // ---- The rule of a count (design §6.2) -----------------------------------

  /// FOR THE LATEST COUNT of each product of [keys] at its location, made at
  /// T with the result C: all movements up to T add up to exactly C. Where
  /// they do not — a sale made before the count arrived after it, a sale
  /// from before it was voided — ONE `COUNT_FIX` dated T says the
  /// difference. Can run any number of times: it writes only when something
  /// is wrong.
  ///
  /// Only for the main device, or a phone on its own ([settleAsMain] asks):
  /// two devices that both corrected would correct twice.
  ///
  /// [movedAt]: what has just moved is dated so — a count from before that
  /// cannot have become wrong (one small read, the usual case of a sale).
  ///
  /// A count from before the end of an archived year stays as it is: the
  /// movements around it are not all there any more ([cutMs]).
  Future<Set<StockKey>> settle(
    Iterable<StockKey> keys, {
    DateTime? movedAt,
  }) async {
    final fixed = <StockKey>{};
    final from = movedAt == null ? null : _ms(movedAt);
    int? cut;
    for (final key in keys) {
      final level = await _level(key.productId, key.locationId);
      final at = level?.countedAt;
      if (at == null || (from != null && at < from)) continue;
      if (at < (cut ??= await cutMs(_db))) continue;
      final counts = await _db.rawQuery(
        'SELECT m.counted_thousandths, m.base_unit_name '
        'FROM stock_movements m '
        'WHERE m.product_id = ? AND m.moved_at = ? AND m.location_id = ? '
        'AND ${MigrationV17.standingCount('m')} ORDER BY m.uuid DESC LIMIT 1',
        [key.productId, at, key.locationId],
      );
      if (counts.isEmpty) continue;
      final counted = counts.first['counted_thousandths']! as int;
      final wrong =
          counted - await _sumUpTo(key.productId, key.locationId, at);
      if (wrong == 0) continue;
      await _db.insert('stock_movements', {
        'type': StockMovementType.countFix.db,
        'moved_at': at,
        'location_id': key.locationId,
        'product_id': key.productId,
        'qty_thousandths': wrong,
        'base_unit_name': counts.first['base_unit_name'],
        'value_base_minor': await valueOf(key.productId, wrong),
      });
      fixed.add(key);
    }
    return fixed;
  }

  /// [settle] on the device whose word counts; nothing on a counter (the
  /// main device does it when the movements get there).
  ///
  /// What was moved in the past may have changed an average: it is worked
  /// out again here, on every device. (Not for [movedAt] = now: a sale asks
  /// for nothing that is not needed to save it.)
  Future<void> settleAsMain(
    Iterable<StockKey> keys, {
    DateTime? movedAt,
  }) async {
    if (keys.isEmpty) return;
    if (await isMain(_db)) await settle(keys, movedAt: movedAt);
    if (movedAt == null) await AverageCosts.refresh(_db);
  }

  /// The main device of a shop, or a phone on its own.
  static Future<bool> isMain(DatabaseExecutor db) async {
    final rows = await db.query('local_state', columns: ['role'], limit: 1);
    return rows.isNotEmpty && rows.first['role'] != 'C';
  }

  /// The end of the last year that was archived with its stock movements
  /// (epoch ms; 0 = none): what there was at a moment before it cannot be
  /// told any more (app 2.0.7).
  static Future<int> cutMs(DatabaseExecutor db) async =>
      (await db.rawQuery('SELECT ${MigrationV18.cutSql} AS cut'))
          .first['cut']! as int;

  /// What there was of a product at a location at [at], by the movements
  /// this device has (that moment included).
  Future<int> stockAt(int productId, int locationId, DateTime at) =>
      _sumUpTo(productId, locationId, _ms(at));

  /// All movements of a product at a location up to [atMs], that moment
  /// included.
  Future<int> _sumUpTo(int productId, int locationId, int atMs) async {
    final level = await _level(productId, locationId);
    if (level == null) return 0;
    final later = await _db.rawQuery(
      'SELECT COALESCE(SUM(qty_thousandths), 0) AS n FROM stock_movements '
      'WHERE product_id = ? AND moved_at > ? AND location_id = ?',
      [productId, atMs, locationId],
    );
    return level.qty - (later.first['n']! as int);
  }

  // ---- Reading -------------------------------------------------------------

  Future<({int qty, int? countedAt})?> _level(
    int productId,
    int locationId,
  ) async {
    final rows = await _db.query(
      'stock_levels',
      columns: ['qty_thousandths', 'counted_at'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, locationId],
      limit: 1,
    );
    return rows.isEmpty
        ? null
        : (
            qty: rows.first['qty_thousandths']! as int,
            countedAt: rows.first['counted_at'] as int?,
          );
  }

  Future<({String? unitName})> _product(int productId) async {
    final rows = await _db.rawQuery(
      'SELECT u.name_ar AS name FROM products p LEFT JOIN units u ON u.id = p.unit_id '
      'WHERE p.id = ?',
      [productId],
    );
    return (unitName: rows.isEmpty ? null : rows.first['name'] as String?);
  }

  /// WHAT [qtyThousandths] OF A PRODUCT ARE WORTH NOW, in the base currency,
  /// by the cost this device knows: the average where there is one, else the
  /// product's own. Null = the cost is unknown (never 0).
  Future<int?> valueOf(int productId, int qtyThousandths) async {
    final rows = await _db.rawQuery('$_costSql WHERE p.id = ?', [productId]);
    return rows.isEmpty ? null : _value(rows.first, qtyThousandths);
  }

  /// [valueOf] for a whole list: every cost read once.
  Future<int? Function(int productId, int qtyThousandths)> costBook() async {
    final costs = {
      for (final row in await _db.rawQuery(_costSql)) row['id']! as int: row,
    };
    return (productId, qty) {
      final row = costs[productId];
      return row == null ? null : _value(row, qty);
    };
  }

  static const String _costSql =
      'SELECT p.id, COALESCE(c.average_e6, p.cost_minor * 1000000) AS cost, '
      'k.decimal_places, k.rate_num, k.rate_den, k.rate_updated_at, '
      'k.code = b.value AS is_base, o.decimal_places AS base_decimals '
      'FROM products p LEFT JOIN stock_costs c ON c.product_id = p.id '
      'JOIN currencies k ON k.code = CASE WHEN c.average_e6 IS NULL '
      'THEN p.cost_currency_code ELSE c.cost_currency_code END '
      "JOIN settings b ON b.key = '${SettingsKeys.baseCurrencyCode}' "
      'JOIN currencies o ON o.code = b.value';

  static int? _value(Map<String, Object?> row, int qtyThousandths) {
    if (row['cost'] == null) return null;
    if (row['is_base'] != 1 && row['rate_updated_at'] == null) return null;
    return stockValueBaseMinor(
      qtyThousandths: qtyThousandths,
      unitCostE6: row['cost']! as int,
      costDecimals: row['decimal_places']! as int,
      costRate: row['is_base'] == 1
          ? RateFraction.one
          : RateFraction(row['rate_num']! as int, row['rate_den']! as int),
      baseDecimals: row['base_decimals']! as int,
    );
  }

  // ---- Writing -------------------------------------------------------------

  /// One movement whose id is calculated: nothing when it is there already.
  Future<StockKey?> _write(Map<String, Object?> row) async {
    final there = await _db.rawQuery(
      'SELECT 1 FROM stock_movements WHERE uuid = ? LIMIT 1',
      [row['uuid']],
    );
    if (there.isNotEmpty) return null;
    await _db.insert('stock_movements', row);
    final product = row['product_id'] as int?;
    final location = row['location_id'] as int?;
    return product == null || location == null
        ? null
        : StockKey(product, location);
  }

  /// What a line moves, in the base unit: a package line keeps it beside
  /// its own quantity.
  static int _baseQty(Map<String, Object?> line) =>
      (line['base_qty_thousandths'] ?? line['qty_thousandths'] ?? 0) as int;

  static String _docNo(Map<String, Object?> row, String column) =>
      documentFileNumber(
        (row['series_no'] as int?) ?? seriesNumberOf(row[column]! as int),
        shownPrefixOf(row['series_prefix'] as String?, row[column]! as int),
      );

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// One product at one location.
class StockKey {
  const StockKey(this.productId, this.locationId);

  final int productId;
  final int locationId;

  @override
  bool operator ==(Object other) =>
      other is StockKey &&
      other.productId == productId &&
      other.locationId == locationId;

  @override
  int get hashCode => Object.hash(productId, locationId);

  @override
  String toString() => 'product $productId at $locationId';
}

/// THE CALCULATED IDS (design §5.3). The first six bytes are the time of the
/// row it belongs to — a movement lands in the index beside its sale — and
/// the rest is a hash of that row's id and what happened to it.
abstract final class StockIds {
  /// Of a line of a sale.
  static const String sale = 'sale';

  /// Of a line of a return: the goods came back; …and went into the bin.
  static const String back = 'return';
  static const String damaged = 'damaged';

  /// Of a line of a purchase, and of a line that went back to the supplier.
  static const String purchase = 'purchase';
  static const String sentBack = 'purchase return';

  /// Of a MOVEMENT: the sale or the purchase was voided, the write-off
  /// cancelled. Of an entry of a supplier's account: its reversal.
  static const String cancelled = 'void';

  /// Of an ARCHIVE RUN (app 2.0.7): what the movements it took of one
  /// product at one place added up to, and what the product cost at its
  /// end — the same row whichever device adds it up.
  static Uint8List archivedStock(Object? run, Object? product, Object? place) =>
      of(run, 'stock ${SyncSchema.uuidText(product)} '
          '${SyncSchema.uuidText(place)}');
  static Uint8List archivedCost(Object? run, Object? product) =>
      of(run, 'cost ${SyncSchema.uuidText(product)}');

  /// Of a line of a transfer (app 2.0.2): out of the sender, into "on the
  /// way" (or the place it was sent to).
  static const String transferOut = 'transfer out';
  static const String transferIn = 'transfer in';

  /// Of a line of a paper about a transfer: in at the place it was sent
  /// to; out of "on the way"; more than was sent, out of the sender; back
  /// at the sender; lost on the way.
  static const String receiptIn = 'receipt in';
  static const String receiptTransit = 'receipt transit';
  static const String receiptExtra = 'receipt extra';
  static const String receiptBack = 'receipt back';
  static const String receiptLost = 'receipt lost';

  static Uint8List of(Object? uuid, String kind) {
    final id = uuid! as Uint8List;
    final hash = sha256.convert([...id, ...kind.codeUnits]).bytes;
    return Uint8List.fromList([
      ...id.take(6),
      ...hash.take(SyncSchema.uuidLength - 6),
    ]);
  }

  /// The SHOP location: one per shop, whatever device makes it — a new main
  /// device that takes over before the old one's row reached it makes the
  /// same row.
  static Uint8List shopLocation(Uint8List? shopId) =>
      _onePerShop(shopId, 'shop location');

  /// "On the way" (app 2.0.2): one per shop as well.
  static Uint8List transitLocation(Uint8List? shopId) =>
      _onePerShop(shopId, 'transit location');

  /// The built-in "Cash purchase (no supplier)": one per shop as well.
  static Uint8List cashSupplier(Uint8List? shopId) =>
      _onePerShop(shopId, 'cash supplier');

  /// A product group: two devices that both make "Drinks" made the same one.
  static Uint8List group(Uint8List? shopId, String nameNorm) =>
      _onePerShop(shopId, 'group $nameNorm');

  static Uint8List _onePerShop(Uint8List? shopId, String what) {
    final hash = sha256.convert([...?shopId, ...utf8.encode(what)]);
    return Uint8List.fromList([
      ...List.filled(6, 0),
      ...hash.bytes.take(SyncSchema.uuidLength - 6),
    ]);
  }
}
