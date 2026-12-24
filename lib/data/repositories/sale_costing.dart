import 'package:sqflite/sqflite.dart';

import '../../core/money/exchange.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/profit.dart';
import '../../domain/models/stock.dart' show AverageCost;

/// THE COST SNAPSHOT OF A SALE (app 1.2.0): what the catalog says a line
/// costs at the moment the invoice is saved, turned into the columns the
/// line keeps (`CostSnapshot`, lib/domain/models/profit.dart).
///
/// Used by `InvoiceRepository.save` INSIDE the invoice's transaction, so the
/// cost a sale stores is the cost that was in force when it was written —
/// never what a screen read a minute earlier.
///
/// A cost is UNKNOWN (null) — never zero — when the product has none, when
/// the line was typed and is no product, or when its cost currency has no
/// exchange rate yet: a profit worked out with a made-up rate is worse than
/// none.
class SaleCosting {
  SaleCosting._(this._currencies, this.baseCurrencyCode);

  final Map<String, ({int decimals, RateFraction rate, bool usable})>
      _currencies;
  final String baseCurrencyCode;

  /// Reads the currency table once for the whole sale.
  static Future<SaleCosting> load(
    DatabaseExecutor db, {
    required String baseCurrencyCode,
  }) async =>
      SaleCosting._(
        {
          for (final row in await db.query('currencies'))
            row['code'] as String: (
              decimals: row['decimal_places'] as int,
              rate: RateFraction(
                row['rate_num'] as int,
                row['rate_den'] as int,
              ),
              // The base currency is 1/1 by definition; any other is usable
              // once its rate was entered.
              usable: row['code'] == baseCurrencyCode ||
                  row['rate_updated_at'] != null,
            ),
        },
        baseCurrencyCode,
      );

  int get _baseDecimals => _currencies[baseCurrencyCode]?.decimals ?? 0;

  /// WHAT ONE PRODUCT COSTS — the one place that is asked (app 2.0.1): its
  /// AVERAGE where the shop enters what it buys (`AverageCosts`: empty on
  /// every device while it does not), otherwise the cost it was given, and
  /// the one of [packageId]. [then]: the average of another moment — or that
  /// there was none — instead of today's (app 2.0.7).
  static Future<ProductCost> costOf(
    DatabaseExecutor db,
    int productId, {
    int? packageId,
    ({AverageCost? average})? then,
  }) async {
    final rows = await db.rawQuery(
      'SELECT p.cost_minor, p.cost_currency_code, c.average_e6, '
      'c.cost_currency_code AS average_currency FROM products p '
      'LEFT JOIN stock_costs c ON c.product_id = p.id WHERE p.id = ?',
      [productId],
    );
    if (rows.isEmpty) return ProductCost.unknown;
    final average = then == null
        ? rows.first['average_e6'] as int?
        : then.average?.averageE6;
    final averageCurrency = then == null
        ? rows.first['average_currency'] as String?
        : then.average?.currencyCode;
    if (average != null && averageCurrency != null) {
      return ProductCost.average(average, averageCurrency);
    }
    final packageCosts = <int, int>{};
    if (packageId != null) {
      final packages = await db.query(
        'product_packages',
        columns: ['cost_minor'],
        where: 'id = ? AND product_id = ?',
        whereArgs: [packageId, productId],
        limit: 1,
      );
      final own = packages.isEmpty ? null : packages.first['cost_minor'] as int?;
      if (own != null) packageCosts[packageId] = own;
    }
    return ProductCost(
      costMinor: rows.first['cost_minor'] as int?,
      currencyCode: rows.first['cost_currency_code'] as String?,
      packageCosts: packageCosts,
    );
  }

  /// The snapshot of a line sold from the catalog; null = cost unknown.
  Future<CostSnapshot?> forLine(
    DatabaseExecutor db, {
    required int productId,
    required InvoiceItem item,
    ({AverageCost? average})? then,
  }) async {
    final cost =
        await costOf(db, productId, packageId: item.packageId, then: then);
    final currency = _currencies[cost.currencyCode];
    if (currency == null || !currency.usable) return null;
    return snapshotCost(
      cost: cost,
      packageId: item.packageId,
      qtyThousandths: item.qtyThousandths,
      baseQtyThousandths: item.baseQtyThousandths,
      costDecimals: currency.decimals,
      costRate: currency.rate,
      baseDecimals: _baseDecimals,
    );
  }

  /// What one prepaid card of a batch cost, in the base currency; null =
  /// unknown (`VoucherRepository.sellForItem` writes the same).
  int? cardCostBaseMinor(int? costMinor, String? currencyCode) {
    final currency = _currencies[currencyCode];
    if (costMinor == null || currency == null) return null;
    return convertMinor(
      amountMinor: costMinor,
      fromDecimals: currency.decimals,
      fromRate: currency.rate,
      toDecimals: _baseDecimals,
      toRate: RateFraction.one,
    );
  }

  /// The snapshot of a line of PREPAID CARDS, once its codes were taken
  /// (`VoucherRepository.sellForItem`): the sum of what each card's batch
  /// cost, as the code row kept it in the base currency. A card from a
  /// batch without a cost falls back to the product's own cost; when that
  /// is unknown too, the whole line is "cost unknown".
  Future<CostSnapshot?> forCards(
    DatabaseExecutor db, {
    required int itemId,
    required int productId,
  }) async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n, '
      'COALESCE(SUM(sold_cost_base_minor), 0) AS cost, '
      'SUM(CASE WHEN sold_cost_base_minor IS NULL THEN 1 ELSE 0 END) AS missing '
      'FROM voucher_codes WHERE invoice_item_id = ?',
      [itemId],
    );
    final cards = (rows.first['n'] as int?) ?? 0;
    if (cards == 0) return null;
    var total = (rows.first['cost'] as int?) ?? 0;
    final missing = (rows.first['missing'] as int?) ?? 0;
    if (missing > 0) {
      final cost = await costOf(db, productId);
      final currency = _currencies[cost.currencyCode];
      final unit = cost.averageE6 ?? cost.costMinor;
      if (unit == null || currency == null || !currency.usable) return null;
      total += lineCostBaseMinor(
        costUnitMinor: unit,
        qtyThousandths: missing * 1000,
        costDecimals: cost.averageE6 == null
            ? currency.decimals
            : currency.decimals + ProductCost.averageDecimals,
        costRate: currency.rate,
        baseDecimals: _baseDecimals,
      );
    }
    return CostSnapshot(
      currencyCode: baseCurrencyCode,
      rate: RateFraction.one,
      basis: CostBasis.codes,
      baseMinor: total,
    );
  }

  /// The cost columns of a line whose cost is unknown.
  static const Map<String, Object?> unknownRow = {
    'cost_unit_minor': null,
    'cost_currency_code': null,
    'cost_rate_num': null,
    'cost_rate_den': null,
    'cost_basis': null,
    'cost_base_minor': null,
  };
}
