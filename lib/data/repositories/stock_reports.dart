import 'package:sqflite/sqflite.dart';

import '../../core/money/exchange.dart';
import '../../core/money/rounding.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/debt.dart' show AgingBucket, AgingClock;
import '../../domain/models/expiry.dart';
import '../../domain/models/stock.dart' show stockValueBaseMinor;
import '../../domain/models/stock_reports.dart';
import 'average_costs.dart';
import 'currency_book.dart';
import 'stock_ledger.dart';
import 'supplier_repository.dart';

/// EXPIRY AND THE REPORTS OF 2.0d (app 2.0.6, docs/inventory-design.md
/// §11.3, §19.1). Read on this device only; on a counter, "as of" its last
/// sync. Each statement is short, so a sale that waits for the database
/// waits for one of them, never for a report.
class StockReports {
  StockReports(this._db);

  final Database _db;

  /// Products looked at in one step.
  static const int _block = 300;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static DateTime? _at(Object? ms) => ms is int
      ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
      : null;

  // ---- Expires soon --------------------------------------------------------

  /// EVERYTHING WITH A DATE UP TO [until] (null = all of it) that is
  /// probably still there: for the whole shop, the oldest goods sold first
  /// ([leftByDate]). The earliest date first.
  Future<List<ExpiringLine>> expiring({DateTime? until}) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const [];
    final products = [
      for (final row in await _db.rawQuery(
        'SELECT p.id, p.name, u.name_ar, u.name_en, '
        '(SELECT COALESCE(SUM(l.qty_thousandths), 0) FROM stock_levels l '
        'JOIN stock_locations k ON k.id = l.location_id '
        "WHERE l.product_id = p.id AND (k.kind = 'TRANSIT' "
        'OR l.counted_at >= ?)) AS qty '
        'FROM products p LEFT JOIN units u ON u.id = p.unit_id '
        'WHERE p.id IN (SELECT product_id FROM purchase_items '
        'WHERE expires_at IS NOT NULL UNION '
        'SELECT product_id FROM stock_movements WHERE expires_at IS NOT NULL '
        'UNION SELECT product_id FROM stocktake_lines '
        'WHERE expires_at IS NOT NULL) '
        'AND ${StockLedger.trackedSql('p')} ORDER BY p.name_norm, p.id',
        [since],
      ))
        if ((row['qty']! as int) > 0) row,
    ];
    if (products.isEmpty) return const [];
    final costs = await (await StockLedger.open(_db))!.costBook();
    final out = <ExpiringLine>[];
    for (var i = 0; i < products.length; i += _block) {
      final some = products.sublist(
        i,
        i + _block < products.length ? i + _block : products.length,
      );
      final lots = await _lots([for (final row in some) row['id']! as int]);
      for (final row in some) {
        final id = row['id']! as int;
        for (final left in leftByDate(row['qty']! as int, lots[id] ?? [])) {
          if (until != null && left.expiresAt.isAfter(until)) break;
          out.add(
            ExpiringLine(
              productId: id,
              name: row['name']! as String,
              unitAr: row['name_ar'] as String?,
              unitEn: row['name_en'] as String?,
              expiresAt: left.expiresAt,
              qtyThousandths: left.qtyThousandths,
              valueBaseMinor: costs(id, left.qtyThousandths),
            ),
          );
        }
      }
    }
    // (Stable: products of one day stay in the order of their names.)
    final order = [for (var i = 0; i < out.length; i++) i]..sort((a, b) {
        final date = out[a].expiresAt.compareTo(out[b].expiresAt);
        return date != 0 ? date : a.compareTo(b);
      });
    return [for (final i in order) out[i]];
  }

  /// The deliveries (less what went back) and the dated counts of
  /// [products].
  Future<Map<int, List<ExpiryLot>>> _lots(List<int> products) async {
    final marks = products.join(', ');
    final out = <int, List<ExpiryLot>>{};
    void add(Object? id, ExpiryLot lot) =>
        (out[id! as int] ??= []).add(lot);
    for (final row in await _db.rawQuery(
      'SELECT t.product_id, h.purchased_at, t.expires_at, '
      't.base_qty_thousandths - (SELECT COALESCE(SUM('
      'r.base_qty_thousandths), 0) FROM purchase_return_items r '
      'WHERE r.purchase_item_id = t.id) AS qty FROM purchase_items t '
      'JOIN purchases h ON h.id = t.purchase_id '
      'WHERE t.product_id IN ($marks) AND h.voided_at IS NULL',
    )) {
      add(
        row['product_id'],
        ExpiryLot(
          at: _at(row['purchased_at'])!,
          qtyThousandths: row['qty']! as int,
          expiresAt: _at(row['expires_at']),
        ),
      );
    }
    for (final row in await _db.rawQuery(
      'SELECT m.product_id, m.moved_at, '
      'COALESCE(m.dated_thousandths, m.counted_thousandths) AS qty, '
      'm.expires_at FROM stock_movements m WHERE m.product_id IN ($marks) '
      'AND m.expires_at IS NOT NULL AND NOT EXISTS (SELECT 1 '
      'FROM stock_movements rv WHERE rv.reverses_id = m.id)',
    )) {
      add(
        row['product_id'],
        ExpiryLot(
          at: _at(row['moved_at'])!,
          qtyThousandths: (row['qty'] as int?) ?? 0,
          expiresAt: _at(row['expires_at']),
          isCount: true,
        ),
      );
    }
    // Of an APPLIED stocktake: its lines that stand.
    for (final row in await _db.rawQuery(
      'SELECT l.product_id, l.counted_at, l.counted_thousandths AS qty, '
      'l.expires_at FROM stocktake_lines l '
      'JOIN stocktakes s ON s.id = l.stocktake_id '
      'WHERE l.product_id IN ($marks) AND l.expires_at IS NOT NULL '
      "AND s.status = 'APPLIED' AND NOT EXISTS (SELECT 1 "
      'FROM stocktake_lines r WHERE r.replaces_id = l.id)',
    )) {
      add(
        row['product_id'],
        ExpiryLot(
          at: _at(row['counted_at'])!,
          qtyThousandths: row['qty']! as int,
          expiresAt: _at(row['expires_at']),
          isCount: true,
        ),
      );
    }
    return out;
  }

  // ---- Slow movers ---------------------------------------------------------

  /// IN STOCK AND NOT SOLD FOR [days] DAYS, the largest value first; what
  /// has no cost comes last. A product that has not been there that long is
  /// not slow. Sales from before inventory was switched on count too: they
  /// are read from the invoices.
  Future<List<SlowLine>> slow({required int days, DateTime? now}) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const [];
    final cut =
        _ms((now ?? ShopClock.now()).subtract(Duration(days: days)));
    final costs = await (await StockLedger.open(_db))!.costBook();
    final out = <SlowLine>[];
    for (final row in await _db.rawQuery(
      'SELECT x.*, (SELECT MAX(i.created_at) FROM invoice_items t '
      'JOIN invoices i ON i.id = t.invoice_id WHERE t.product_id = x.id '
      'AND i.voided_at IS NULL) AS invoiced_at, '
      '(SELECT MAX(m.moved_at) FROM stock_movements m '
      "WHERE m.product_id = x.id AND m.type = 'PURCHASE') AS bought_at "
      'FROM (SELECT p.id, p.name, p.name_norm, p.created_at, '
      'u.name_ar, u.name_en, '
      'SUM(CASE WHEN l.qty_thousandths > 0 THEN l.qty_thousandths ELSE 0 END) '
      'AS qty, MAX(l.last_sale_at) AS sold_at '
      'FROM stock_levels l JOIN products p ON p.id = l.product_id '
      'JOIN stock_locations k ON k.id = l.location_id '
      'LEFT JOIN units u ON u.id = p.unit_id '
      "WHERE k.kind != 'TRANSIT' AND l.counted_at >= ? "
      'AND ${StockLedger.trackedSql('p')} GROUP BY p.id) x '
      'WHERE x.qty > 0 AND COALESCE(x.sold_at, 0) < ?',
      [since, cut],
    )) {
      final sold = [
        row['sold_at'] as int?,
        row['invoiced_at'] as int?,
      ].nonNulls.fold<int?>(null, (a, b) => a == null || b > a ? b : a);
      if (sold != null && sold >= cut) continue;
      final made = (row['created_at'] as int?) ?? 0;
      // (Never sold: slow only once it has been there that long.)
      if (sold == null && made > cut) continue;
      final id = row['id']! as int;
      final qty = row['qty']! as int;
      out.add(
        SlowLine(
          productId: id,
          name: row['name']! as String,
          unitAr: row['name_ar'] as String?,
          unitEn: row['name_en'] as String?,
          qtyThousandths: qty,
          valueBaseMinor: costs(id, qty),
          lastSaleAt: _at(sold),
          since: _at((row['bought_at'] as int?) ?? made),
        ),
      );
    }
    return out
      ..sort((a, b) {
        final value =
            (b.valueBaseMinor ?? -1).compareTo(a.valueBaseMinor ?? -1);
        return value != 0 ? value : a.name.compareTo(b.name);
      });
  }

  // ---- Purchases -----------------------------------------------------------

  static int _toBase(Map<String, Object?> row, int minor) => convertMinor(
        amountMinor: minor,
        fromDecimals: row['decimals']! as int,
        fromRate: RateFraction(row['rate_num']! as int, row['rate_den']! as int),
        toDecimals: row['base_decimals']! as int,
        toRate: RateFraction.one,
      );

  static const String _money =
      'h.rate_num, h.rate_den, c.decimal_places AS decimals, '
      'b.decimal_places AS base_decimals';

  static const String _moneyJoin =
      'JOIN currencies c ON c.code = h.currency_code '
      'JOIN currencies b ON b.code = h.base_currency_code';

  /// THE PURCHASES of [from] … [to] (end not included) that stand, by
  /// supplier, product or month, the largest first (months: newest first).
  /// In the base currency at the rate of each purchase. What went back to
  /// the supplier is counted in the period it went back in.
  Future<List<PurchaseSumLine>> purchases({
    required DateTime from,
    required DateTime to,
    required PurchaseGrouping by,
  }) async {
    final span = [_ms(from), _ms(to)];
    final sums = <Object?, _Sum>{};
    _Sum of(Object? key, String name) => sums[key] ??= _Sum(name);
    if (by == PurchaseGrouping.product) {
      for (final row in await _db.rawQuery(
        'SELECT t.product_id, t.product_name, p.name, u.name_ar, u.name_en, '
        't.purchase_id, t.base_qty_thousandths AS qty, t.cost_total_minor, '
        '$_money FROM purchase_items t '
        'JOIN purchases h ON h.id = t.purchase_id $_moneyJoin '
        'LEFT JOIN products p ON p.id = t.product_id '
        'LEFT JOIN units u ON u.id = p.unit_id '
        'WHERE h.voided_at IS NULL AND h.purchased_at >= ? '
        'AND h.purchased_at < ?',
        span,
      )) {
        final sum = _product(sums, row);
        final cost = row['cost_total_minor'] as int?;
        sum
          ..papers.add(row['purchase_id'])
          ..qty += row['qty']! as int;
        if (cost == null) {
          sum.missing++;
        } else {
          sum.bought += _toBase(row, cost);
        }
      }
      for (final row in await _db.rawQuery(
        'SELECT t.product_id, t.product_name, p.name, u.name_ar, u.name_en, '
        't.base_qty_thousandths AS qty, t.total_minor, $_money '
        'FROM purchase_return_items t '
        'JOIN purchase_returns h ON h.id = t.purchase_return_id $_moneyJoin '
        'LEFT JOIN products p ON p.id = t.product_id '
        'LEFT JOIN units u ON u.id = p.unit_id '
        'WHERE h.returned_at >= ? AND h.returned_at < ?',
        span,
      )) {
        _product(sums, row)
          ..qty -= row['qty']! as int
          ..returned += _toBase(row, (row['total_minor'] as int?) ?? 0);
      }
    } else {
      final supplier = by == PurchaseGrouping.supplier;
      for (final (table, at, returned) in [
        ('purchases', 'purchased_at', false),
        ('purchase_returns', 'returned_at', true),
      ]) {
        for (final row in await _db.rawQuery(
          'SELECT h.id, h.supplier_id, s.name, s.is_cash, h.$at AS at, '
          'h.total_base_minor AS total'
          '${returned ? '' : ', h.prices_missing AS missing'} '
          'FROM $table h LEFT JOIN suppliers s ON s.id = h.supplier_id '
          'WHERE ${returned ? '' : 'h.voided_at IS NULL AND '}'
          'h.$at >= ? AND h.$at < ?',
          span,
        )) {
          final local = _at(row['at'])!.toLocal();
          final month = DateTime(local.year, local.month);
          final sum = of(
            supplier ? row['supplier_id'] : month,
            supplier && row['is_cash'] != 1 ? '${row['name'] ?? ''}' : '',
          );
          if (!supplier) sum.month = month;
          if (returned) {
            sum.returned += row['total']! as int;
          } else {
            sum
              ..papers.add(row['id'])
              ..bought += row['total']! as int;
            if (row['missing'] == 1) sum.missing++;
          }
        }
      }
    }
    final out = [
      for (final MapEntry(:key, value: sum) in sums.entries)
        PurchaseSumLine(
          id: key is int ? key : null,
          name: sum.name,
          month: sum.month,
          purchases: sum.papers.length,
          qtyThousandths: by == PurchaseGrouping.product ? sum.qty : null,
          unitAr: sum.unitAr,
          unitEn: sum.unitEn,
          boughtBaseMinor: sum.bought,
          returnedBaseMinor: sum.returned,
          pricesMissing: sum.missing,
        ),
    ];
    return out
      ..sort((a, b) {
        if (a.month != null && b.month != null) {
          return b.month!.compareTo(a.month!);
        }
        final amount = b.netBaseMinor.compareTo(a.netBaseMinor);
        return amount != 0 ? amount : a.name.compareTo(b.name);
      });
  }

  static _Sum _product(Map<Object?, _Sum> sums, Map<String, Object?> row) {
    final name = (row['name'] ?? row['product_name'] ?? '') as String;
    return (sums[row['product_id'] ?? 'gone $name'] ??= _Sum(name))
      ..unitAr = row['name_ar'] as String?
      ..unitEn = row['name_en'] as String?;
  }

  /// THE PRICE HISTORY of [productId]: every purchase of it that stands,
  /// newest first, each compared with the one before it in its currency.
  Future<List<PricePoint>> priceHistory(int productId, {int limit = 200}) async {
    final rows = await _db.rawQuery(
      'SELECT h.id, h.purchased_at, h.supplier_name, s.is_cash, '
      'h.currency_code, t.qty_thousandths, t.unit_name, t.unit_price_minor, '
      't.package_factor_thousandths AS factor, t.cost_total_minor AS cost, '
      't.base_qty_thousandths AS base FROM purchase_items t '
      'JOIN purchases h ON h.id = t.purchase_id '
      'LEFT JOIN suppliers s ON s.id = h.supplier_id '
      'WHERE t.product_id = ? AND h.voided_at IS NULL '
      'ORDER BY h.purchased_at DESC, h.id DESC, t.sort_order LIMIT ?',
      [productId, limit],
    );
    int? costOf(Map<String, Object?> row) {
      final cost = row['cost'] as int?;
      final base = row['base']! as int;
      return cost == null || base <= 0
          ? null
          : divRoundHalfUp(
              BigInt.from(cost) * BigInt.from(1000) * BigInt.from(1000000),
              BigInt.from(base),
            );
    }

    final out = <PricePoint>[];
    for (final (index, row) in rows.indexed) {
      final cost = costOf(row);
      int? change;
      if (cost != null) {
        for (final older in rows.skip(index + 1)) {
          if (older['currency_code'] != row['currency_code']) continue;
          final before = costOf(older);
          if (before == null) continue;
          if (before > 0) {
            change = divRoundHalfUp(
              BigInt.from(cost) * BigInt.from(10000),
              BigInt.from(before),
            ) -
                10000;
          }
          break;
        }
      }
      out.add(
        PricePoint(
          purchaseId: row['id']! as int,
          at: _at(row['purchased_at'])!,
          supplierName:
              row['is_cash'] == 1 ? '' : (row['supplier_name'] as String?) ?? '',
          currencyCode: row['currency_code']! as String,
          qtyThousandths: row['qty_thousandths']! as int,
          unitName: row['unit_name'] as String?,
          unitPriceMinor: row['unit_price_minor'] as int?,
          packageFactorThousandths: row['factor'] as int?,
          costE6: cost,
          changeBp: change,
        ),
      );
    }
    return out;
  }

  // ---- What we owe ---------------------------------------------------------

  /// WHAT IS UNPAID, per supplier and currency, by how old the purchase is
  /// (0–30, 31–60, 61–90 days, older), the largest first.
  Future<List<OwedByAge>> owedByAge({DateTime? now}) async {
    final clock = AgingClock(now ?? ShopClock.now());
    final sums = <(int, String), List<int>>{};
    final late = <(int, String), int>{};
    final suppliers = <int, OwedByAge>{};
    for (final item in await SupplierRepository(_db).toPay()) {
      final key = (item.supplier.id, item.currencyCode);
      final ages = sums[key] ??= List.filled(AgingBucket.values.length, 0);
      ages[clock.bucketOf(item.datedAt).index] += item.unpaidMinor;
      if (clock.isOverdue(item.dueAt)) {
        late[key] = (late[key] ?? 0) + item.unpaidMinor;
      }
      suppliers[item.supplier.id] ??= OwedByAge(
        supplier: item.supplier,
        currencyCode: item.currencyCode,
        byAge: const [],
      );
    }
    return [
      for (final MapEntry(:key, value: ages) in sums.entries)
        OwedByAge(
          supplier: suppliers[key.$1]!.supplier,
          currencyCode: key.$2,
          byAge: ages,
          overdueMinor: late[key] ?? 0,
        ),
    ]..sort((a, b) {
        final code = a.currencyCode.compareTo(b.currencyCode);
        return code != 0 ? code : b.totalMinor.compareTo(a.totalMinor);
      });
  }

  // ---- Stock on a past day -------------------------------------------------

  /// WHAT THERE WAS AT THE END OF [day] (local) at [locationId], or — null —
  /// in the whole shop with what was on the way: everything that moved up
  /// to then, as this device knows it today (a sale voided since was never
  /// there). Worth what it cost ON THAT DAY where the shop entered its
  /// purchases; else the cost the product has today.
  Future<PastStock> onDay(DateTime day, {int? locationId}) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const PastStock(before: true);
    final local = day.toLocal();
    final end = DateTime(local.year, local.month, local.day + 1)
        .subtract(const Duration(milliseconds: 1));
    final to = _ms(end);
    if (to < since) return const PastStock(before: true);
    // The sales of an archived year are not in the ledger any more: a day in
    // it cannot be told; from its end on they are one number.
    final cut = await StockLedger.cutMs(_db);
    if (to < cut - 1) return PastStock(archivedUntil: _at(cut));
    final place = locationId == null ? '' : 'AND m.location_id = $locationId ';
    final kept = locationId == null ? '' : 'WHERE a.location_id = $locationId ';
    // Only what was COUNTED by then at the place: before that the number
    // says nothing.
    final rows = await _db.rawQuery(
      'SELECT x.id, x.qty, p.name, u.name_ar, u.name_en, '
      '(SELECT 1 FROM stock_costs c WHERE c.product_id = x.id '
      'AND c.average_e6 IS NOT NULL) AS averaged '
      'FROM (SELECT y.product_id AS id, SUM(y.qty) AS qty FROM ('
      'SELECT z.product_id, z.location_id, SUM(z.qty) AS qty, '
      'MAX(z.known) AS known FROM ('
      'SELECT m.product_id, m.location_id, SUM(m.qty_thousandths) AS qty, '
      "MAX(CASE WHEN m.type IN ('OPENING', 'COUNT') AND m.moved_at >= $since "
      "THEN 1 WHEN k.kind = 'TRANSIT' THEN 1 ELSE 0 END) AS known "
      'FROM stock_movements m JOIN stock_locations k ON k.id = m.location_id '
      'WHERE m.product_id IS NOT NULL AND m.moved_at <= ? $place'
      'GROUP BY m.product_id, m.location_id UNION ALL '
      'SELECT a.product_id, a.location_id, a.qty_thousandths, 0 '
      'FROM archived_stock a $kept) z '
      'GROUP BY z.product_id, z.location_id) y '
      'WHERE y.known = 1 GROUP BY y.product_id) x '
      'JOIN products p ON p.id = x.id LEFT JOIN units u ON u.id = p.unit_id '
      'WHERE x.qty != 0 AND ${StockLedger.trackedSql('p')} '
      'ORDER BY p.name_norm, p.id',
      [to],
    );
    final ledger = (await StockLedger.open(_db))!;
    final costs = await ledger.costBook();
    final averages = await AverageCosts.at(
      _db,
      [
        for (final row in rows)
          if (row['averaged'] == 1 && (row['qty']! as int) > 0)
            row['id']! as int,
      ],
      end,
      since: await AverageCosts.since(_db),
    );
    final book = await CurrencyBook.load(_db);
    final lines = <PastStockLine>[];
    final below = <PastStockLine>[];
    var unknown = 0;
    for (final row in rows) {
      final id = row['id']! as int;
      final qty = row['qty']! as int;
      int? value;
      if (qty > 0) {
        final then = averages[id];
        value = then?.averageE6 == null
            ? costs(id, qty)
            : _worth(book, then!.averageE6!, then.currencyCode!, qty);
      }
      final line = PastStockLine(
        productId: id,
        name: row['name']! as String,
        unitAr: row['name_ar'] as String?,
        unitEn: row['name_en'] as String?,
        qtyThousandths: qty,
        valueBaseMinor: value,
      );
      if (qty < 0) {
        below.add(line);
        continue;
      }
      if (value == null) unknown++;
      lines.add(line);
    }
    lines.sort(
      (a, b) => (b.valueBaseMinor ?? -1).compareTo(a.valueBaseMinor ?? -1),
    );
    return PastStock(
      lines: lines,
      belowZero: below,
      unknownCost: unknown,
      before: rows.isEmpty,
    );
  }

  /// What a quantity at a cost in some currency is worth in the base
  /// currency, at the rate of today.
  static int? _worth(CurrencyBook book, int costE6, String code, int qty) {
    final rate = book.rate(code);
    return rate == null
        ? null
        : stockValueBaseMinor(
            qtyThousandths: qty,
            unitCostE6: costE6,
            costDecimals: book.decimals(code),
            costRate: rate,
            baseDecimals: book.baseDecimals,
          );
  }
}

class _Sum {
  _Sum(this.name);

  final String name;
  DateTime? month;
  final Set<Object?> papers = {};
  int qty = 0;
  String? unitAr;
  String? unitEn;
  int bought = 0;
  int returned = 0;
  int missing = 0;
}
