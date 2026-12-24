import 'package:sqflite/sqflite.dart';

import '../../core/format/series_number.dart';
import '../../domain/models/profit.dart';
import 'device_scope.dart';

/// One row of "profit per product / per customer / per kind".
class ProfitRow {
  const ProfitRow({
    required this.groupKey,
    required this.name,
    this.entityId,
    required this.lineCount,
    this.qtyThousandths = 0,
    required this.figures,
  });

  /// `p<id>` / `n<normalized name>` for a product, `c<id>` / `n<name>` for a
  /// customer, `GOODS` / `SERVICE` for a kind.
  final String groupKey;

  /// The name on the most recent sale of the period.
  final String name;

  /// The product's or the customer's id while it still exists.
  final int? entityId;

  /// Invoice lines sold in the period.
  final int lineCount;

  /// Net quantity in the product's base unit (products only).
  final int qtyThousandths;

  /// Net of returns. `netSalesBaseMinor` is everything sold of it;
  /// `coveredNetBaseMinor` the part with a cost.
  final ProfitFigures figures;
}

/// How a profit table is ordered.
enum ProfitRanking {
  /// The biggest gross profit first — "most profitable".
  profit,

  /// The best margin first.
  margin,

  /// The biggest net sales first.
  sales,
}

/// One line of the "sold below cost" list.
class BelowCostLine {
  const BelowCostLine({
    required this.invoiceId,
    required this.invoiceNo,
    this.seriesPrefix,
    required this.soldAt,
    this.productId,
    required this.productName,
    required this.qtyThousandths,
    this.unitName,
    required this.netBaseMinor,
    required this.costBaseMinor,
  });

  final int invoiceId;

  /// The number the invoice is stored under; what is shown is [seriesNo].
  final int invoiceNo;

  /// The number a person sees (app 1.4.0): see `Invoice.seriesNo`.
  int get seriesNo => seriesNumberOf(invoiceNo);

  /// The "Device prefix" the number was given with (app 1.3.0); null = none.
  final String? seriesPrefix;
  final DateTime soldAt;
  final int? productId;
  final String productName;
  final int qtyThousandths;
  final String? unitName;

  /// What the line earned (after its share of the invoice discount, without
  /// the tax) and what it cost, both in the base currency.
  final int netBaseMinor;
  final int costBaseMinor;

  /// What was lost on it.
  int get lossBaseMinor => costBaseMinor - netBaseMinor;
}

/// The profit of ONE invoice, net of everything returned from it since.
class InvoiceProfit {
  const InvoiceProfit({
    required this.figures,
    required this.lineCount,
    required this.unknownCostLines,
    required this.hasSnapshots,
  });

  final ProfitFigures figures;
  final int lineCount;

  /// Lines whose cost is unknown — left out of the profit.
  final int unknownCostLines;

  /// False for an invoice saved before version 1.2.0: its lines carry no
  /// net revenue and no cost, so there is no profit to show.
  final bool hasSnapshots;
}

/// PROFIT REPORTS (app 1.2.0), from the snapshots every sale and return
/// stores (lib/domain/models/profit.dart) — SQL sums over indexed columns,
/// nothing is added up in Dart.
///
/// THE RULES, the same in every query:
/// - a sale counts on its own day, a RETURN on the day of the return;
/// - a voided invoice counts nowhere (and can have no returns);
/// - a line without a cost is left out of the profit and its net sales out
///   of the "covered" figure — the coverage says so;
/// - a line saved before version 1.2.0 has no snapshot at all: it is part of
///   the period's net sales (from the invoice totals) and never covered;
/// - days that were ARCHIVED (their invoices exported and removed) come
///   from `archived_days`, which keeps exactly these sums per day.
class ProfitRepository {
  ProfitRepository(this._db);

  final DatabaseExecutor _db;

  static const String _live = 'i.voided_at IS NULL';

  /// SQL: THE NET SALES A RETURN TAKES BACK, without the tax — `r` is the
  /// return. The sum of its lines' own net revenue (what each line earned,
  /// by ITS tax rate and its share of the discount), so that what is sold
  /// and what comes back are told by the same lines: a period whose every
  /// line has a cost is covered 100 %, also when an invoice with two tax
  /// rates comes back in part. (The return's `tax_base_minor` is the tax
  /// books' figure — the invoice's blended proportion — and can differ from
  /// the line's by a few units there.) A return of lines from before
  /// version 1.2.0 has no line figures: its refund less its tax.
  ///
  /// The archive of a year keeps the same sum per day
  /// (`archived_days.returns_net_base_minor`).
  static const String returnNetSql =
      'CASE WHEN EXISTS (SELECT 1 FROM invoice_return_items x '
      'WHERE x.return_id = r.id AND x.net_base_minor IS NULL) '
      'OR NOT EXISTS (SELECT 1 FROM invoice_return_items x '
      'WHERE x.return_id = r.id) '
      'THEN r.refund_base_minor - COALESCE(r.tax_base_minor, 0) '
      'ELSE (SELECT SUM(x.net_base_minor) FROM invoice_return_items x '
      'WHERE x.return_id = r.id) END';

  /// The profit figures of [from] (inclusive) to [to] (exclusive).
  ///
  /// [deviceNo] (app 1.4.1): null = the whole shop; otherwise what that
  /// device sold and took back (`DeviceScope`) — a sale by its invoice
  /// number, a return by the RETURN's — the same in every query here. The
  /// archived days of the period belong to no device and are then left out
  /// (`ProfitFigures.archivedLeftOut`).
  ///
  /// [locationId] (app 2.0.7, a van): what was sold FROM that place
  /// (`invoices.location_id`), and what came back of it, wherever it came
  /// back to. Archived days belong to no place either.
  Future<ProfitFigures> summary({
    required DateTime from,
    required DateTime to,
    int? deviceNo,
    int? locationId,
  }) async {
    final sale = DeviceScope.number('i.invoice_no', deviceNo) +
        (locationId == null ? '' : ' AND +i.location_id = $locationId');
    final back = DeviceScope.number('r.return_no', deviceNo) +
        (locationId == null
            ? ''
            : ' AND EXISTS (SELECT 1 FROM invoices v '
                'WHERE v.id = r.invoice_id AND v.location_id = $locationId)');
    final range = [
      from.toUtc().millisecondsSinceEpoch,
      to.toUtc().millisecondsSinceEpoch,
    ];
    final row = (await _db.rawQuery(
      'SELECT '
      // Net sales without the tax, from the invoice totals (every sale is
      // in it, with or without a snapshot) and what the returns took back.
      '(SELECT COALESCE(SUM(i.total_base_minor - i.tax_base_minor), 0) '
      'FROM invoices i '
      'WHERE i.created_at >= ? AND i.created_at < ? AND $_live$sale) '
      'AS sold, '
      '(SELECT COALESCE(SUM($returnNetSql), 0) FROM invoice_returns r '
      'WHERE r.created_at >= ? AND r.created_at < ?$back) AS returned, '
      // The archived days of the period.
      '(SELECT COUNT(*) FROM archived_days d '
      'WHERE d.day_start >= ? AND d.day_start < ?) AS archived_days, '
      '(SELECT COALESCE(SUM(d.total_base_minor - d.tax_base_minor '
      '- d.returns_net_base_minor), 0) '
      'FROM archived_days d '
      'WHERE d.day_start >= ? AND d.day_start < ?) AS archived_net, '
      '(SELECT COALESCE(SUM(d.covered_net_base_minor '
      '- d.returned_net_base_minor), 0) FROM archived_days d '
      'WHERE d.day_start >= ? AND d.day_start < ?) AS archived_covered, '
      '(SELECT COALESCE(SUM(d.cogs_base_minor '
      '- d.returned_cogs_base_minor), 0) FROM archived_days d '
      'WHERE d.day_start >= ? AND d.day_start < ?) AS archived_cogs',
      [for (var i = 0; i < 6; i++) ...range],
    ))
        .first;
    final sold = (await _db.rawQuery(
      'SELECT COALESCE(SUM(it.net_base_minor), 0) AS covered, '
      'COALESCE(SUM(it.cost_base_minor), 0) AS cogs '
      'FROM invoices i JOIN invoice_items it ON it.invoice_id = i.id '
      'WHERE i.created_at >= ? AND i.created_at < ? AND $_live$sale '
      'AND it.cost_base_minor IS NOT NULL AND it.net_base_minor IS NOT NULL',
      range,
    ))
        .first;
    final returned = (await _db.rawQuery(
      'SELECT COALESCE(SUM(it.net_base_minor), 0) AS covered, '
      'COALESCE(SUM(it.cost_base_minor), 0) AS cogs '
      'FROM invoice_returns r '
      'JOIN invoice_return_items it ON it.return_id = r.id '
      'WHERE r.created_at >= ? AND r.created_at < ?$back '
      'AND it.cost_base_minor IS NOT NULL AND it.net_base_minor IS NOT NULL',
      range,
    ))
        .first;
    int n(Map<String, Object?> from, String key) => (from[key] as int?) ?? 0;
    // One device's figures: an archived day is one sum for the whole shop.
    final whole = deviceNo == null && locationId == null;
    int kept(String key) => whole ? n(row, key) : 0;
    return ProfitFigures(
      netSalesBaseMinor:
          n(row, 'sold') - n(row, 'returned') + kept('archived_net'),
      coveredNetBaseMinor: n(sold, 'covered') -
          n(returned, 'covered') +
          kept('archived_covered'),
      cogsBaseMinor:
          n(sold, 'cogs') - n(returned, 'cogs') + kept('archived_cogs'),
      includesArchived: whole && n(row, 'archived_days') > 0,
      archivedLeftOut: !whole && n(row, 'archived_days') > 0,
    );
  }

  /// LOSSES (app 2.0.1, docs/inventory-design.md §7.5, Q7): what was written
  /// off — less what was cancelled of it — and what was missing when it was
  /// counted, less what was found, at the cost it had then, per period of
  /// [periods]. More than 0 = lost. A first count is no loss, nor is what a
  /// late sale corrected about one.
  ///
  /// Read product by product through the one index of the ledger: only the
  /// movements of the periods are looked at.
  Future<List<int>> losses(
    List<({DateTime from, DateTime to})> periods, {
    int? deviceNo,
    int? locationId,
  }) async {
    final out = <int>[];
    for (final period in periods) {
      final rows = await _db.rawQuery(
        'SELECT -COALESCE(SUM(m.value_base_minor), 0) AS lost '
        'FROM products p CROSS JOIN stock_movements m '
        'ON m.product_id = p.id AND m.moved_at >= ? AND m.moved_at < ? '
        "AND (m.type IN ('WRITE_OFF', 'REVERSAL', 'COUNT') "
        "OR (m.type = 'COUNT_FIX' AND EXISTS (SELECT 1 "
        'FROM stock_movements c WHERE c.product_id = m.product_id '
        'AND c.moved_at = m.moved_at AND c.location_id = m.location_id '
        "AND c.type = 'COUNT')))"
        '${DeviceScope.stamp('m.device_id', deviceNo)}'
        '${locationId == null ? '' : ' AND m.location_id = $locationId'}',
        [
          period.from.toUtc().millisecondsSinceEpoch,
          period.to.toUtc().millisecondsSinceEpoch,
        ],
      );
      out.add((rows.first['lost'] as int?) ?? 0);
    }
    return out;
  }

  /// The figures of several periods at once — the days of a week, the months
  /// of a year — in the order given. Each is one indexed range read.
  Future<List<ProfitFigures>> series(
    List<({DateTime from, DateTime to})> periods, {
    int? deviceNo,
  }) async =>
      [
        for (final period in periods)
          await summary(
            from: period.from,
            to: period.to,
            deviceNo: deviceNo,
          ),
      ];

  /// SQL: one row per sold line and one (negative) per returned line of the
  /// period, with the columns [key] and [entity] say to group by. `it` is
  /// the line, `i` the invoice (or the return, in the second half).
  String _lines({
    required String saleKey,
    required String saleEntity,
    required String saleName,
    required String returnKey,
    required String returnEntity,
    required String returnName,
    String saleWhere = '',
    String returnWhere = '',
    int? deviceNo,
  }) =>
      'SELECT $saleKey AS gkey, $saleEntity AS entity_id, '
      'i.created_at AS last_at, $saleName AS name, 1 AS sales, '
      'COALESCE(it.base_qty_thousandths, it.qty_thousandths) AS qty, '
      'it.net_base_minor AS net, '
      'CASE WHEN it.cost_base_minor IS NOT NULL THEN it.net_base_minor '
      'ELSE 0 END AS covered, '
      'COALESCE(it.cost_base_minor, 0) AS cogs '
      'FROM invoices i JOIN invoice_items it ON it.invoice_id = i.id '
      'WHERE i.created_at >= ? AND i.created_at < ? AND $_live'
      '${DeviceScope.number('i.invoice_no', deviceNo)} '
      'AND it.net_base_minor IS NOT NULL $saleWhere '
      'UNION ALL '
      'SELECT $returnKey, $returnEntity, 0, $returnName, 0, '
      '-COALESCE(it.base_qty_thousandths, it.qty_thousandths), '
      '-it.net_base_minor, '
      '-(CASE WHEN it.cost_base_minor IS NOT NULL THEN it.net_base_minor '
      'ELSE 0 END), '
      '-COALESCE(it.cost_base_minor, 0) '
      'FROM invoice_returns i '
      'JOIN invoice_return_items it ON it.return_id = i.id '
      // Here `i` is the RETURN: the device that took the goods back.
      'WHERE i.created_at >= ? AND i.created_at < ?'
      '${DeviceScope.number('i.return_no', deviceNo)} '
      'AND it.net_base_minor IS NOT NULL $returnWhere';

  static String _order(ProfitRanking ranking) => switch (ranking) {
        // A row without a cost has no profit — not a profit of zero: it
        // comes after every row that has one, a loss included.
        ProfitRanking.profit =>
          'CASE WHEN SUM(covered) != 0 OR SUM(cogs) != 0 THEN 0 ELSE 1 END, '
              '(SUM(covered) - SUM(cogs)) DESC, SUM(net) DESC',
        ProfitRanking.margin =>
          'CASE WHEN SUM(covered) > 0 '
              'THEN (SUM(covered) - SUM(cogs)) * 10000 / SUM(covered) '
              'ELSE -1000000000 END DESC, SUM(net) DESC',
        ProfitRanking.sales => 'SUM(net) DESC, SUM(sales) DESC',
      };

  Future<List<ProfitRow>> _grouped(
    String lines, {
    required DateTime from,
    required DateTime to,
    required ProfitRanking ranking,
    required int limit,
    bool costKnownOnly = false,
  }) async {
    final fromMs = from.toUtc().millisecondsSinceEpoch;
    final toMs = to.toUtc().millisecondsSinceEpoch;
    final rows = await _db.rawQuery(
      // The bare columns of a group with one MAX() come from the row of that
      // maximum: the name of the most recent sale (a return carries 0).
      'SELECT gkey, entity_id, MAX(last_at) AS last_at, name, '
      'SUM(sales) AS sales, SUM(qty) AS qty, SUM(net) AS net, '
      'SUM(covered) AS covered, SUM(cogs) AS cogs '
      'FROM ($lines) GROUP BY gkey '
      // Only RETURNED in the period (sold before it): not a row of it.
      'HAVING SUM(sales) > 0 '
      '${costKnownOnly ? 'AND (SUM(covered) != 0 OR SUM(cogs) != 0) ' : ''}'
      'ORDER BY ${_order(ranking)} LIMIT ?',
      [fromMs, toMs, fromMs, toMs, limit],
    );
    return [
      for (final row in rows)
        ProfitRow(
          groupKey: row['gkey'] as String,
          name: (row['name'] as String?) ?? '',
          entityId: row['entity_id'] as int?,
          lineCount: (row['sales'] as int?) ?? 0,
          qtyThousandths: (row['qty'] as int?) ?? 0,
          figures: ProfitFigures(
            netSalesBaseMinor: (row['net'] as int?) ?? 0,
            coveredNetBaseMinor: (row['covered'] as int?) ?? 0,
            cogsBaseMinor: (row['cogs'] as int?) ?? 0,
          ),
        ),
    ];
  }

  static const String _productKey =
      "CASE WHEN it.product_id IS NOT NULL THEN 'p' || it.product_id "
      "ELSE 'n' || it.product_name_norm END";

  /// Profit per product, net of returns. With [costKnownOnly] only the
  /// products that have a cost on at least one line — the "most profitable"
  /// table; without it a product whose cost is unknown is a row too (its
  /// `figures.hasCost` is false: "cost unknown").
  Future<List<ProfitRow>> byProduct({
    required DateTime from,
    required DateTime to,
    ProfitRanking ranking = ProfitRanking.profit,
    int limit = 100,
    bool costKnownOnly = false,
    int? deviceNo,
    int? groupId,
  }) =>
      _grouped(
        _lines(
          saleKey: _productKey,
          saleEntity: 'it.product_id',
          saleName: 'it.product_name',
          returnKey: _productKey,
          returnEntity: 'it.product_id',
          returnName: 'it.product_name',
          saleWhere: inGroupSql('it.product_id', groupId),
          returnWhere: inGroupSql('it.product_id', groupId),
          deviceNo: deviceNo,
        ),
        from: from,
        to: to,
        ranking: ranking,
        limit: limit,
        costKnownOnly: costKnownOnly,
      );

  /// ` AND the product is in the group` (app 2.0.1; 0 = in none, nothing
  /// that was sold without being a product), or nothing. A product counts
  /// with the group it is in TODAY.
  static String inGroupSql(String column, int? groupId) => switch (groupId) {
        null => '',
        0 => ' AND $column IN (SELECT id FROM products '
            'WHERE group_id IS NULL)',
        final id => ' AND $column IN (SELECT id FROM products '
            'WHERE group_id = $id)',
      };

  static const String _customerKey =
      "CASE WHEN i.customer_id IS NOT NULL THEN 'c' || i.customer_id "
      "ELSE 'n' || COALESCE(i.customer_name_norm, '') END";

  /// Profit per customer (invoices with a customer on them), from the
  /// snapshots on the invoice and on the return.
  Future<List<ProfitRow>> byCustomer({
    required DateTime from,
    required DateTime to,
    ProfitRanking ranking = ProfitRanking.profit,
    int limit = 100,
    int? deviceNo,
  }) =>
      _grouped(
        _lines(
          deviceNo: deviceNo,
          saleKey: _customerKey,
          saleEntity: 'i.customer_id',
          saleName: 'i.customer_name',
          returnKey: _customerKey,
          returnEntity: 'i.customer_id',
          returnName: 'i.customer_name',
          saleWhere: 'AND i.customer_name IS NOT NULL',
          returnWhere: 'AND i.customer_name IS NOT NULL',
        ),
        from: from,
        to: to,
        ranking: ranking,
        limit: limit,
      );

  /// Profit per KIND of what was sold: goods, and services / cards. The
  /// catalog has no product categories; this is its one built-in split.
  Future<List<ProfitRow>> byKind({
    required DateTime from,
    required DateTime to,
    int? deviceNo,
  }) =>
      _grouped(
        _lines(
          deviceNo: deviceNo,
          saleKey: 'it.kind',
          saleEntity: 'NULL',
          saleName: 'it.kind',
          returnKey: 'it.kind',
          returnEntity: 'NULL',
          returnName: 'it.kind',
        ),
        from: from,
        to: to,
        ranking: ProfitRanking.sales,
        limit: 10,
      );

  /// SOLD BELOW COST: the lines of the period that earned less than they
  /// cost, the biggest loss first. A line that came back whole since is not
  /// in it.
  Future<List<BelowCostLine>> belowCost({
    required DateTime from,
    required DateTime to,
    int limit = 200,
    int? deviceNo,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT i.id AS invoice_id, i.invoice_no AS invoice_no, '
      'i.series_prefix AS series_prefix, '
      'i.created_at AS created_at, it.product_id AS product_id, '
      'it.product_name AS product_name, it.qty_thousandths AS qty, '
      'it.unit_name AS unit_name, it.net_base_minor AS net, '
      'it.cost_base_minor AS cost '
      'FROM invoices i JOIN invoice_items it ON it.invoice_id = i.id '
      'WHERE i.created_at >= ? AND i.created_at < ? AND $_live'
      '${DeviceScope.number('i.invoice_no', deviceNo)} '
      'AND it.cost_base_minor IS NOT NULL AND it.net_base_minor IS NOT NULL '
      'AND it.net_base_minor < it.cost_base_minor '
      'AND COALESCE((SELECT SUM(rt.qty_thousandths) '
      'FROM invoice_return_items rt WHERE rt.invoice_item_id = it.id), 0) '
      '< it.qty_thousandths '
      'ORDER BY (it.cost_base_minor - it.net_base_minor) DESC, '
      'i.created_at DESC, it.id DESC LIMIT ?',
      [
        from.toUtc().millisecondsSinceEpoch,
        to.toUtc().millisecondsSinceEpoch,
        limit,
      ],
    );
    return [
      for (final row in rows)
        BelowCostLine(
          invoiceId: row['invoice_id'] as int,
          invoiceNo: row['invoice_no'] as int,
          seriesPrefix: shownPrefixOf(
            row['series_prefix'] as String?,
            row['invoice_no'] as int?,
          ),
          soldAt: DateTime.fromMillisecondsSinceEpoch(
            row['created_at'] as int,
            isUtc: true,
          ).toLocal(),
          productId: row['product_id'] as int?,
          productName: row['product_name'] as String,
          qtyThousandths: row['qty'] as int,
          unitName: row['unit_name'] as String?,
          netBaseMinor: row['net'] as int,
          costBaseMinor: row['cost'] as int,
        ),
    ];
  }

  /// The profit of invoice [invoiceId] as it stands: what it sold less what
  /// was returned from it, whenever that was. Zero figures for a voided one.
  Future<InvoiceProfit> ofInvoice(int invoiceId) async {
    final sold = (await _db.rawQuery(
      'SELECT COUNT(*) AS n, '
      'SUM(CASE WHEN it.net_base_minor IS NULL THEN 1 ELSE 0 END) AS old, '
      'SUM(CASE WHEN it.cost_base_minor IS NULL THEN 1 ELSE 0 END) AS unknown, '
      'COALESCE(SUM(it.net_base_minor), 0) AS net, '
      'COALESCE(SUM(CASE WHEN it.cost_base_minor IS NOT NULL '
      'THEN it.net_base_minor ELSE 0 END), 0) AS covered, '
      'COALESCE(SUM(it.cost_base_minor), 0) AS cogs, '
      'MAX(i.voided_at) AS voided '
      'FROM invoice_items it JOIN invoices i ON i.id = it.invoice_id '
      'WHERE it.invoice_id = ?',
      [invoiceId],
    ))
        .first;
    final returned = (await _db.rawQuery(
      'SELECT COALESCE(SUM(it.net_base_minor), 0) AS net, '
      'COALESCE(SUM(CASE WHEN it.cost_base_minor IS NOT NULL '
      'THEN it.net_base_minor ELSE 0 END), 0) AS covered, '
      'COALESCE(SUM(it.cost_base_minor), 0) AS cogs '
      'FROM invoice_returns r '
      'JOIN invoice_return_items it ON it.return_id = r.id '
      'WHERE r.invoice_id = ?',
      [invoiceId],
    ))
        .first;
    int n(Map<String, Object?> from, String key) => (from[key] as int?) ?? 0;
    final lines = n(sold, 'n');
    final voided = sold['voided'] != null;
    return InvoiceProfit(
      figures: voided
          ? ProfitFigures.zero
          : ProfitFigures(
              netSalesBaseMinor: n(sold, 'net') - n(returned, 'net'),
              coveredNetBaseMinor:
                  n(sold, 'covered') - n(returned, 'covered'),
              cogsBaseMinor: n(sold, 'cogs') - n(returned, 'cogs'),
            ),
      lineCount: lines,
      unknownCostLines: n(sold, 'unknown'),
      hasSnapshots: lines > 0 && n(sold, 'old') == 0,
    );
  }
}
