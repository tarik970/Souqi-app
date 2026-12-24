import 'package:sqflite/sqflite.dart';

import '../../domain/models/stock.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';

/// A place that still has a product the place on screen is short of (design
/// §11.1): "Warehouse: 96 → move 24".
class StockElsewhere {
  const StockElsewhere({
    required this.place,
    required this.qtyThousandths,
    this.moveThousandths,
  });

  final StockLocation place;
  final int qtyThousandths;

  /// What may go without making that place short itself, as much as is
  /// wanted; null = nobody said how much is wanted (no minimum, no "fill up
  /// to").
  final int? moveThousandths;
}

/// The goods of one place: what they are worth (base currency, the costs
/// this device knows).
class PlaceStockLine {
  const PlaceStockLine({
    required this.place,
    required this.products,
    required this.valueBaseMinor,
    required this.unknownCost,
    required this.belowZero,
  });

  final StockLocation place;

  /// Products with a number other than 0.
  final int products;
  final int valueBaseMinor;

  /// Of [products]: how many have no cost and are in no total.
  final int unknownCost;

  /// Products below zero: listed apart, never subtracted.
  final int belowZero;
}

/// The movements of a period by type: how many lines, how much (base
/// units, added up only for the sign), what they were worth.
class PlaceMoveLine {
  const PlaceMoveLine({
    required this.type,
    required this.lines,
    required this.inThousandths,
    required this.outThousandths,
    required this.valueBaseMinor,
  });

  final StockMovementType? type;
  final int lines;
  final int inThousandths;
  final int outThousandths;
  final int valueBaseMinor;
}

/// What went missing in a period: write-offs by reason, and the differences
/// counting found ([reason] null), by person and place.
class PlaceLossLine {
  const PlaceLossLine({
    required this.reason,
    required this.isCount,
    required this.userName,
    required this.locationId,
    required this.lines,
    required this.valueBaseMinor,
  });

  final WriteOffReason? reason;

  /// A count found less (or more) than there should have been.
  final bool isCount;
  final String? userName;
  final int? locationId;
  final int lines;

  /// Lost goods are negative; a count that found more is positive.
  final int valueBaseMinor;
}

/// THE REPORTS OF SEVERAL PLACES (app 2.0.2, docs/inventory-design.md §11.1,
/// §19.1): stock and value per place with what is on the way, movements by
/// type, losses by reason, person and place — and, for the stock list, the
/// places that still have what one is short of. Read on this device only:
/// on a counter, "as of" its last sync.
class PlaceReports {
  PlaceReports(this._db);

  final Database _db;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  /// THE PLACES THAT STILL HAVE [productIds], for products short at
  /// [locationId]: counted there, more than their own minimum. Nothing
  /// while the shop has one place. [here]: product id → (stock, min,
  /// fill-to) at the short place, to say how much to move.
  Future<Map<int, List<StockElsewhere>>> elsewhere(
    Map<int, StockOnHand> here, {
    required int locationId,
  }) async {
    if (here.isEmpty || !await StockLedger.severalPlaces(_db)) return const {};
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const {};
    final places = {
      for (final row in await _db.query(
        'stock_locations',
        where: "is_active = 1 AND kind != 'TRANSIT' AND id != ?",
        whereArgs: [locationId],
      ))
        row['id']! as int: StockLocation.fromMap(row),
    };
    if (places.isEmpty) return const {};
    final out = <int, List<StockElsewhere>>{};
    final ids = here.keys.toList();
    for (var i = 0; i < ids.length; i += 400) {
      final some = ids.sublist(i, i + 400 < ids.length ? i + 400 : ids.length);
      for (final row in await _db.rawQuery(
        'SELECT l.product_id, l.location_id, l.qty_thousandths AS qty, '
        'r.min_thousandths AS min FROM stock_levels l '
        'LEFT JOIN stock_rules r ON r.product_id = l.product_id '
        'AND r.location_id = l.location_id '
        'WHERE l.product_id IN (${List.filled(some.length, '?').join(', ')}) '
        'AND l.location_id != ? AND l.counted_at >= ? '
        'AND l.qty_thousandths > COALESCE(r.min_thousandths, 0) '
        'ORDER BY l.qty_thousandths DESC',
        [...some, locationId, since],
      )) {
        final place = places[row['location_id']! as int];
        if (place == null) continue;
        final productId = row['product_id']! as int;
        final qty = row['qty']! as int;
        final spare = qty - ((row['min'] as int?) ?? 0);
        final short = here[productId]!;
        final target = short.fillToThousandths ??
            ((short.minThousandths ?? 0) > 0 ? short.minThousandths! * 2 : null);
        final need = target == null ? null : target - short.qtyThousandths;
        out.putIfAbsent(productId, () => []).add(
              StockElsewhere(
                place: place,
                qtyThousandths: qty,
                moveThousandths: need == null || need <= 0
                    ? null
                    : (need < spare ? need : spare),
              ),
            );
      }
    }
    return out;
  }

  /// STOCK AND VALUE PER PLACE, the shop first, "on the way" last (only
  /// when something is on it).
  Future<List<PlaceStockLine>> stockPerPlace() async {
    final stock = StockRepository(_db);
    final out = <PlaceStockLine>[];
    final rows = await _db.query(
      'stock_locations',
      where: 'is_active = 1',
      orderBy: "kind = 'SHOP' DESC, kind = 'TRANSIT', sort_order, id",
    );
    for (final row in rows) {
      final place = StockLocation.fromMap(row);
      if (place.isTransit) {
        if (await _onTheWay(place) case final line?) out.add(line);
        continue;
      }
      final report = await stock.value(locationId: place.id);
      out.add(
        PlaceStockLine(
          place: place,
          products: report.lines.length,
          valueBaseMinor: report.totalBaseMinor,
          unknownCost: report.unknownCost,
          belowZero: report.belowZero.length,
        ),
      );
    }
    return out;
  }

  /// "On the way" is never counted: what is on it is known from the
  /// transfers alone (it starts at nothing). Null when nothing is on it.
  Future<PlaceStockLine?> _onTheWay(StockLocation place) async {
    final ledger = await StockLedger.open(_db);
    if (ledger == null) return null;
    final costs = await ledger.costBook();
    var products = 0;
    var value = 0;
    var unknown = 0;
    var below = 0;
    for (final row in await _db.query(
      'stock_levels',
      columns: ['product_id', 'qty_thousandths'],
      where: 'location_id = ? AND qty_thousandths != 0',
      whereArgs: [place.id],
    )) {
      final qty = row['qty_thousandths']! as int;
      if (qty < 0) {
        below++;
        continue;
      }
      products++;
      final worth = costs(row['product_id']! as int, qty);
      if (worth == null) {
        unknown++;
      } else {
        value += worth;
      }
    }
    if (products == 0 && below == 0) return null;
    return PlaceStockLine(
      place: place,
      products: products,
      valueBaseMinor: value,
      unknownCost: unknown,
      belowZero: below,
    );
  }

  /// Where the ledger begins to be complete: the sales and returns from
  /// before it were archived (app 2.0.7). Null = it is complete.
  Future<DateTime?> archivedUntil() async {
    final cut = await StockLedger.cutMs(_db);
    return cut == 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(cut, isUtc: true);
  }

  /// THE MOVEMENTS of [from] … [to] (end not included) by type, at
  /// [locationId] or (null) everywhere. A transfer between two places of
  /// the shop shows on both sides.
  Future<List<PlaceMoveLine>> moves({
    required DateTime from,
    required DateTime to,
    int? locationId,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT m.type, COUNT(*) AS n, '
      'SUM(CASE WHEN m.qty_thousandths > 0 THEN m.qty_thousandths ELSE 0 END) '
      'AS qty_in, '
      'SUM(CASE WHEN m.qty_thousandths < 0 THEN -m.qty_thousandths ELSE 0 END) '
      'AS qty_out, COALESCE(SUM(m.value_base_minor), 0) AS value '
      'FROM stock_movements m WHERE m.moved_at >= ? AND m.moved_at < ? '
      "AND m.type != 'COST' "
      '${locationId == null ? '' : 'AND m.location_id = ? '}'
      'GROUP BY m.type ORDER BY n DESC',
      [_ms(from), _ms(to), ?locationId],
    );
    return [
      for (final row in rows)
        PlaceMoveLine(
          type: StockMovementType.fromDb(row['type']),
          lines: row['n']! as int,
          inThousandths: (row['qty_in'] as int?) ?? 0,
          outThousandths: (row['qty_out'] as int?) ?? 0,
          valueBaseMinor: row['value']! as int,
        ),
    ];
  }

  /// THE LOSSES of [from] … [to]: write-offs (taken back ones left out) and
  /// what counting found, by reason, person and place, the largest value
  /// first.
  Future<List<PlaceLossLine>> losses({
    required DateTime from,
    required DateTime to,
    int? locationId,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT m.type, m.reason, u.name AS user_name, m.location_id, '
      'COUNT(*) AS n, COALESCE(SUM(m.value_base_minor), 0) AS value '
      'FROM stock_movements m '
      'LEFT JOIN users u ON u.id = m.created_by_user_id '
      'WHERE m.moved_at >= ? AND m.moved_at < ? '
      "AND (m.type = 'WRITE_OFF' OR (m.type IN ('COUNT', 'COUNT_FIX') "
      'AND m.qty_thousandths != 0)) '
      'AND NOT EXISTS (SELECT 1 FROM stock_movements b '
      'WHERE b.reverses_id = m.id) '
      '${locationId == null ? '' : 'AND m.location_id = ? '}'
      'GROUP BY m.type, m.reason, u.name, m.location_id '
      'ORDER BY value, n DESC',
      [_ms(from), _ms(to), ?locationId],
    );
    return [
      for (final row in rows)
        PlaceLossLine(
          isCount: row['type'] != StockMovementType.writeOff.db,
          reason: row['type'] == StockMovementType.writeOff.db
              ? WriteOffReason.fromDb(row['reason'])
              : null,
          userName: row['user_name'] as String?,
          locationId: row['location_id'] as int?,
          lines: row['n']! as int,
          valueBaseMinor: row['value']! as int,
        ),
    ];
  }
}
