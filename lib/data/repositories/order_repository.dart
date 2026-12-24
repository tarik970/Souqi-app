import 'package:sqflite/sqflite.dart';

import '../../core/format/document_number.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/product.dart';
import '../../domain/models/purchase.dart';
import '../../domain/models/purchase_order.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import 'audit_repository.dart';
import 'counter_repository.dart';
import 'purchase_switch.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';
import 'supplier_merge_repository.dart';

/// Which orders a list shows.
enum OrderFilter { open, all, cancelled }

/// WHAT TO ORDER, AND THE ORDERS THAT WERE SENT (app 2.0.6,
/// docs/inventory-design.md §11.2).
///
/// AN ORDER MOVES NOTHING AND OWES NOTHING. It is kept so that "already
/// ordered" is known and receiving can start from its lines. How much of a
/// line is still open is never stored: it is what was ordered, less what the
/// purchases THAT STAND say came for it ([received]) — so partial
/// deliveries leave the rest open, a voided purchase opens it again, and two
/// counters that both received for one order are both counted, in whatever
/// order their rows arrive.
///
/// EVERY DEVICE may order and cancel, offline; an order is never changed. A
/// cancelled one stays cancelled (`SyncReceiver`).
class OrderRepository {
  OrderRepository(this._db);

  final Database _db;

  static const _counters = CounterRepository();

  static const int pageSize = 60;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// What came for order line [alias], in base units.
  static String received(String alias) =>
      '(SELECT COALESCE(SUM(ri.base_qty_thousandths), 0) '
      'FROM purchase_items ri JOIN purchases rp ON rp.id = ri.purchase_id '
      'WHERE ri.order_item_id = $alias.id AND rp.voided_at IS NULL)';

  // ---- What to order -------------------------------------------------------

  /// WHAT EVERY PRODUCT ON SALE NEEDS, for the whole shop, as this device
  /// knows it: nothing is asked of another one. [coverDays]: how many days
  /// an order should last. [only]: these products — also those nobody
  /// counted.
  ///
  /// The sums come from the covering index of the movements; five thousand
  /// products are a fraction of a second.
  Future<List<OrderSuggestion>> suggestions({
    int coverDays = orderDefaultCoverDays,
    Set<int>? only,
    bool packages = true,
    DateTime? now,
  }) async {
    final ledgerSince = await StockLedger.switchedOnAt(_db);
    if (ledgerSince == null || (only != null && only.isEmpty)) {
      return const [];
    }
    final at = _ms(now ?? ShopClock.now());
    const day = Duration.millisecondsPerDay;
    final from = at - orderSalesDays * day;
    // The sales of an archived year are not in the ledger any more: its days
    // are not looked at, instead of being days without a sale.
    final cut = await StockLedger.cutMs(_db);
    final some = only == null ? '' : 'AND p.id IN (${only.join(', ')}) ';

    // The stock, place by place.
    final stock = <int, ({int stock, int way, bool below, bool counted})>{};
    final places = <int, Map<int, int>>{};
    for (final row in await _db.rawQuery(
      'SELECT l.product_id, l.location_id, l.qty_thousandths AS qty, '
      "l.counted_at, k.kind = 'TRANSIT' AS way FROM stock_levels l "
      'JOIN stock_locations k ON k.id = l.location_id',
    )) {
      final id = row['product_id']! as int;
      final qty = row['qty']! as int;
      final had = stock[id] ??
          (stock: 0, way: 0, below: false, counted: false);
      if (row['way'] == 1) {
        stock[id] = (
          stock: had.stock,
          way: had.way + (qty > 0 ? qty : 0),
          below: had.below,
          counted: had.counted,
        );
      } else if (((row['counted_at'] as int?) ?? -1) >= ledgerSince) {
        if (only == null || only.contains(id)) {
          (places[id] ??= {})[row['location_id']! as int] = qty;
        }
        stock[id] = (
          stock: had.stock + (qty > 0 ? qty : 0),
          way: had.way,
          below: had.below || qty < 0,
          counted: true,
        );
      }
    }
    final sold = <int, int>{
      for (final row in await _db.rawQuery(
        'SELECT m.product_id, SUM(m.qty_thousandths) AS qty '
        'FROM stock_movements m WHERE m.product_id IS NOT NULL '
        "AND m.moved_at >= ? AND m.type IN ('SALE', 'SALE_VOID', 'RETURN') "
        'GROUP BY m.product_id',
        [from],
      ))
        row['product_id']! as int: -(row['qty']! as int),
    };
    final out = await _daysOut(places, since: ledgerSince, at: at, cut: cut);
    final ordered = await orderedOpen();
    final rules = {
      for (final row in await _db.rawQuery(
        'SELECT r.product_id, SUM(r.min_thousandths) AS low, '
        'SUM(r.fill_to_thousandths) AS fill FROM stock_rules r '
        'JOIN stock_locations k ON k.id = r.location_id '
        'WHERE k.is_active = 1 GROUP BY r.product_id',
      ))
        row['product_id']! as int: row,
    };
    // (With MAX the other columns are those of the row it was found in.)
    final last = {
      for (final row in await _db.rawQuery(
        'SELECT t.product_id, h.supplier_id, s.is_cash, s.is_active, '
        't.package_id, t.package_factor_thousandths AS factor, '
        't.unit_price_minor, h.currency_code, MAX(h.purchased_at) AS at '
        'FROM purchase_items t JOIN purchases h ON h.id = t.purchase_id '
        'JOIN suppliers s ON s.id = h.supplier_id '
        'WHERE h.voided_at IS NULL AND t.product_id IS NOT NULL '
        'GROUP BY t.product_id',
      ))
        row['product_id']! as int: row,
    };
    // (A shop that does not sell in packages orders by the piece.)
    final packs = <int, List<OrderPackage>>{};
    for (final row in !packages
        ? const <Map<String, Object?>>[]
        : await _db.rawQuery(
            'SELECT k.id, k.product_id, k.factor_thousandths, '
            'u.name_ar, u.name_en '
            'FROM product_packages k JOIN units u ON u.id = k.unit_id '
            'ORDER BY k.factor_thousandths DESC, k.id',
          )) {
      (packs[row['product_id']! as int] ??= []).add(
        OrderPackage(
          id: row['id']! as int,
          unitAr: row['name_ar'] as String?,
          unitEn: row['name_en'] as String?,
          factorThousandths: row['factor_thousandths']! as int,
        ),
      );
    }
    final deliveryDays = {
      for (final row in await _db.query(
        'suppliers',
        columns: ['id', 'delivery_days'],
        where: 'is_active = 1 AND is_cash = 0',
      ))
        row['id']! as int: row['delivery_days'] as int?,
    };
    // Card products: the stock is the codes that can be sold.
    final cards = {
      for (final row in await _db.rawQuery(
        "SELECT c.product_id, SUM(c.status = 'AVAILABLE') AS here, "
        "SUM(c.status = 'SOLD' AND c.sold_at >= ?) AS sold "
        'FROM voucher_codes c GROUP BY c.product_id',
        [from],
      ))
        row['product_id']! as int: row,
    };
    final cardsOut = await _cardDaysOut(
      {
        for (final MapEntry(:key, :value) in cards.entries)
          if (only == null || only.contains(key))
            key: (value['here'] as int?) ?? 0,
      },
      at: at,
    );

    final all = <OrderSuggestion>[];
    for (final row in await _db.rawQuery(
      'SELECT p.id, p.name, p.code, p.supplier_id, p.created_at, '
      'p.sold_from_code_stock AS codes, p.low_stock_threshold AS low, '
      'u.name_ar, u.name_en, '
      '(SELECT MIN(m.moved_at) FROM stock_movements m '
      'WHERE m.product_id = p.id) AS first_at '
      'FROM products p LEFT JOIN units u ON u.id = p.unit_id '
      'WHERE p.is_active = 1 AND (${StockLedger.trackedSql('p')} '
      'OR p.sold_from_code_stock = 1) $some'
      'ORDER BY p.name_norm, p.id',
    )) {
      final id = row['id']! as int;
      final codes = row['codes'] == 1;
      final was = last[id];
      final own = row['supplier_id'] as int?;
      final chosen = own != null && deliveryDays.containsKey(own);
      final bought = was != null &&
              was['is_cash'] == 0 &&
              was['is_active'] == 1
          ? was['supplier_id'] as int?
          : null;
      final supplier = chosen ? own : bought;
      final here = stock[id];
      final card = cards[id];
      final soldQty = codes
          ? ((card?['sold'] as int?) ?? 0) * 1000
          : (sold[id] ?? 0);
      final first =
          (codes ? row['created_at'] : row['first_at']) as int? ?? at;
      var known = ((at - first + day ~/ 2) ~/ day)
          .clamp(orderSalesDaysMin, orderSalesDays);
      if (!codes && cut > from) {
        final looked = (at - cut + day ~/ 2) ~/ day;
        if (looked < known) known = looked < 1 ? 1 : looked;
      }
      final without = (codes ? cardsOut[id] : out[id]) ?? 0;
      final days = orderDaysInStock(knownDays: known, daysOut: without);
      final rule = rules[id];
      final min = codes
          ? ((row['low'] as int?) ?? 0) * 1000
          : rule?['low'] as int?;
      final typed = codes ? null : rule?['fill'] as int?;
      final suggested = suggestedFillTo(
        soldThousandths: soldQty,
        days: days,
        deliveryDays: (supplier == null ? null : deliveryDays[supplier]) ??
            orderDefaultDeliveryDays,
        coverDays: coverDays,
      );
      // At least what it takes not to be low again at once.
      final floor = (min ?? 0) * 2;
      final package = _packageOf(packs[id], was);
      all.add(
        OrderSuggestion(
          productId: id,
          name: row['name']! as String,
          code: row['code'] as String?,
          unitAr: row['name_ar'] as String?,
          unitEn: row['name_en'] as String?,
          supplierId: supplier,
          supplierChosen: chosen,
          stockThousandths: codes
              ? ((card?['here'] as int?) ?? 0) * 1000
              : here?.stock ?? 0,
          onTheWayThousandths: codes ? 0 : here?.way ?? 0,
          orderedThousandths: ordered[id] ?? 0,
          soldThousandths: soldQty < 0 ? 0 : soldQty,
          salesDays: days,
          daysOut: without,
          fillToThousandths:
              typed ?? (suggested > floor ? suggested : floor),
          fillToTyped: typed != null,
          minThousandths: min,
          package: package,
          lastPriceMinor: was == null
              ? null
              : _priceFor(
                  was['unit_price_minor'] as int?,
                  was['factor'] as int?,
                  package?.factorThousandths,
                ),
          lastPriceCurrency: was?['currency_code'] as String?,
          fromCodeStock: codes,
          belowZero: here?.below ?? false,
          counted: codes || (here?.counted ?? false),
        ),
      );
    }
    return all;
  }

  /// The package it was last bought in; never bought: the largest it has.
  /// Bought by the piece: by the piece.
  static OrderPackage? _packageOf(
    List<OrderPackage>? packages,
    Map<String, Object?>? last,
  ) {
    if (packages == null) return null;
    if (last == null) {
      return packages.first.factorThousandths > 1000 ? packages.first : null;
    }
    final id = last['package_id'];
    final factor = last['factor'];
    if (id == null && factor == null) return null;
    for (final package in packages) {
      if (package.id == id) return package;
    }
    // (The package was made again since: the one that holds as much.)
    for (final package in packages) {
      if (package.factorThousandths == factor) return package;
    }
    return packages.first;
  }

  /// The last price, of what is ordered now; null when it was of another
  /// package (nothing is guessed).
  static int? _priceFor(int? price, int? wasFactor, int? factor) =>
      wasFactor == factor ? price : null;

  /// The product order line [alias] is of NOW: one that was merged away
  /// ("Merge duplicates") stands for the active product of the same name.
  /// (The merge moves the lines it finds; an order another device made while
  /// it was offline comes later.)
  static String _standing(String alias) =>
      'COALESCE((SELECT n.id FROM products p JOIN products n '
      'ON n.name_norm = p.name_norm AND n.is_active = 1 '
      'WHERE p.id = $alias.product_id AND p.is_active = 0 '
      'ORDER BY n.id LIMIT 1), $alias.product_id)';

  /// WHAT IS ORDERED AND HAS NOT COME: product → base units.
  Future<Map<int, int>> orderedOpen() async {
    final out = <int, int>{};
    for (final row in await _db.rawQuery(
      'SELECT ${_standing('o')} AS product_id, '
      'o.base_qty_thousandths - ${received('o')} AS n '
      'FROM purchase_order_items o JOIN purchase_orders h ON h.id = o.order_id '
      'WHERE h.cancelled_at IS NULL AND o.product_id IS NOT NULL',
    )) {
      final open = row['n']! as int;
      if (open <= 0) continue;
      final id = row['product_id']! as int;
      out[id] = (out[id] ?? 0) + open;
    }
    return out;
  }

  /// The suppliers [all] says something is to be ordered from, those without
  /// one last.
  Future<List<OrderSupplier>> suppliersOf(List<OrderSuggestion> all) async {
    final counts = <int?, int>{};
    for (final line in all) {
      if (!line.counted || line.orderThousandths <= 0) continue;
      counts[line.supplierId] = (counts[line.supplierId] ?? 0) + 1;
    }
    final rows = await _db.query(
      'suppliers',
      columns: ['id', 'name', 'phone', 'delivery_days'],
      where: 'is_active = 1 AND is_cash = 0',
      orderBy: 'name_norm, id',
    );
    return [
      for (final row in rows)
        if (counts[row['id']] case final int products)
          OrderSupplier(
            id: row['id']! as int,
            name: row['name']! as String,
            phone: row['phone'] as String?,
            deliveryDays: row['delivery_days'] as int?,
            products: products,
          ),
      if (counts[null] case final int products)
        OrderSupplier(id: null, name: '', products: products),
    ];
  }

  /// ON HOW MANY OF THE LAST 30 DAYS EACH PRODUCT WAS OUT OF STOCK at all
  /// of its [places] (product → place → what it has now), rounded; days
  /// before it was first counted are not looked at. Products that never were
  /// are not in it.
  ///
  /// Only those are read back that can have been: a product that has more
  /// now than came in the 30 days was never without.
  Future<Map<int, int>> _daysOut(
    Map<int, Map<int, int>> places, {
    required int since,
    required int at,
    int cut = 0,
  }) async {
    var from = at - orderSalesDays * Duration.millisecondsPerDay;
    if (cut > from) from = cut;
    final low = {
      for (final MapEntry(:key, :value) in places.entries) key: {...value},
    };
    for (final row in await _db.rawQuery(
      'SELECT m.product_id, m.location_id, SUM(m.qty_thousandths) AS came '
      'FROM stock_movements m WHERE m.product_id IS NOT NULL '
      'AND m.moved_at >= ? AND m.qty_thousandths > 0 '
      'GROUP BY m.product_id, m.location_id',
      [from],
    )) {
      final levels = low[row['product_id']];
      final place = row['location_id'] as int?;
      final had = levels?[place];
      if (had != null) levels![place!] = had - (row['came']! as int);
    }
    final ids = [
      for (final MapEntry(:key, :value) in low.entries)
        if (!value.values.any((qty) => qty > 0)) key,
    ];
    final out = <int, int>{};
    for (var i = 0; i < ids.length; i += 300) {
      final marks =
          ids.sublist(i, i + 300 < ids.length ? i + 300 : ids.length).join(', ');
      final first = {
        for (final row in await _db.rawQuery(
          'SELECT m.product_id, MIN(m.moved_at) AS at FROM stock_movements m '
          'WHERE m.product_id IN ($marks) AND m.moved_at >= $since '
          "AND m.type IN ('OPENING', 'COUNT') GROUP BY m.product_id",
        ))
          row['product_id']! as int: row['at']! as int,
      };
      final steps = <int, List<StockStep>>{};
      for (final row in await _db.rawQuery(
        'SELECT m.product_id, m.location_id, m.moved_at, m.type, '
        'm.qty_thousandths AS qty FROM stock_movements m '
        'WHERE m.product_id IN ($marks) AND m.moved_at >= ? '
        'ORDER BY m.product_id, m.moved_at DESC',
        [from],
      )) {
        final id = row['product_id']! as int;
        final place = row['location_id'] as int?;
        // (On the way, or at a place where nobody counted it.)
        if (!places[id]!.containsKey(place)) continue;
        (steps[id] ??= []).add((
          at: row['moved_at']! as int,
          place: place!,
          qty: row['qty']! as int,
          sale: row['type'] == 'SALE',
        ));
      }
      for (final id in ids.skip(i).take(300)) {
        final days = daysWithoutStock(
          levels: places[id]!,
          steps: steps[id] ?? const [],
          start: (first[id] ?? from) < cut ? cut : first[id] ?? from,
          at: at,
        );
        if (days > 0) out[id] = days;
      }
    }
    return out;
  }

  /// The same of the products sold from card codes: [here] = how many codes
  /// each has now.
  Future<Map<int, int>> _cardDaysOut(
    Map<int, int> here, {
    required int at,
  }) async {
    if (here.isEmpty) return const {};
    final from = at - orderSalesDays * Duration.millisecondsPerDay;
    final marks = here.keys.join(', ');
    final steps = <int, List<StockStep>>{};
    void add(Map<String, Object?> row, int sign) =>
        (steps[row['product_id']! as int] ??= []).add((
          at: row['at']! as int,
          place: 0,
          qty: sign * (row['n']! as int),
          sale: false,
        ));
    for (final row in await _db.rawQuery(
      'SELECT product_id, created_at AS at, COUNT(*) AS n FROM voucher_codes '
      'WHERE product_id IN ($marks) AND created_at >= ? '
      'GROUP BY product_id, created_at',
      [from],
    )) {
      add(row, 1);
    }
    for (final row in await _db.rawQuery(
      "SELECT product_id, CASE status WHEN 'SOLD' THEN sold_at "
      'ELSE status_changed_at END AS at, COUNT(*) AS n FROM voucher_codes '
      "WHERE product_id IN ($marks) AND status != 'AVAILABLE' "
      'AND at >= ? GROUP BY product_id, at',
      [from],
    )) {
      add(row, -1);
    }
    final first = {
      for (final row in await _db.rawQuery(
        'SELECT product_id, MIN(created_at) AS at FROM voucher_codes '
        'WHERE product_id IN ($marks) GROUP BY product_id',
      ))
        row['product_id']! as int: row['at']! as int,
    };
    final out = <int, int>{};
    for (final MapEntry(key: id, value: left) in here.entries) {
      final days = daysWithoutStock(
        levels: {0: left},
        steps: (steps[id] ?? [])..sort((a, b) => b.at.compareTo(a.at)),
        start: first[id] ?? from,
        at: at,
      );
      if (days > 0) out[id] = days;
    }
    return out;
  }

  // ---- An order ------------------------------------------------------------

  /// KEEPS AN ORDER as sent to [supplierId], with a number of this device's
  /// own series. [currencyCode]: of the prices on it; null = none are kept.
  /// Returns its id.
  Future<int> save({
    required int supplierId,
    required List<OrderLine> lines,
    String? currencyCode,
    String? note,
  }) async {
    final wanted = [
      for (final line in lines)
        if (line.qtyThousandths > 0 && line.baseThousandths > 0) line,
    ];
    if (wanted.isEmpty) {
      throw const PurchaseException(PurchaseBlocker.nothing);
    }
    return _db.transaction((txn) async {
      await StockRepository.mayWrite(txn);
      if (!await PurchaseSwitch.isOn(txn)) {
        throw StateError('purchases are off');
      }
      var rows = await txn.query(
        'suppliers',
        where: 'id = ?',
        whereArgs: [supplierId],
      );
      if (rows.isEmpty) throw const PurchaseException(PurchaseBlocker.gone);
      // (Merged into another one while the list was on screen.)
      final own = SyncSchema.uuidText(rows.first['uuid']);
      final kept = await SupplierMergeRepository.keptOf(txn, own);
      if (kept != null && kept != own) {
        final other = await txn.query(
          'suppliers',
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText(kept)],
        );
        if (other.isNotEmpty) rows = other;
      }
      final supplier = rows.first;
      for (final line in wanted) {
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
      final id = await txn.insert('purchase_orders', {
        'order_no': await _counters.next(txn, CounterRepository.purchaseOrderNo),
        'supplier_id': supplier['id'],
        'supplier_name': supplier['name'],
        'ordered_at': _ms(ShopClock.now()),
        'currency_code': currencyCode,
        'note': _blankToNull(note),
      });
      for (final (index, line) in wanted.indexed) {
        final package = line.packageId == null
            ? const <Map<String, Object?>>[]
            : await txn.query(
                'product_packages',
                columns: ['id'],
                where: 'id = ?',
                whereArgs: [line.packageId],
              );
        await txn.insert('purchase_order_items', {
          'order_id': id,
          'product_id': line.productId,
          'package_id': package.isEmpty ? null : line.packageId,
          'sort_order': index,
          'product_name': line.name,
          'product_code': _blankToNull(line.code),
          'unit_name': line.unitName,
          'qty_thousandths': line.qtyThousandths,
          'package_factor_thousandths': line.packageFactorThousandths,
          'base_qty_thousandths': line.baseThousandths,
          'base_unit_name': line.baseUnitName ?? line.unitName,
          'unit_price_minor': currencyCode == null ? null : line.priceMinor,
        });
      }
      await AuditRepository(txn).log(
        AuditAction.orderSend,
        entityType: 'order',
        entityId: id,
        details: {
          'doc': await _docNo(txn, id),
          'supplier': supplier['name'],
          'products': wanted.length,
          'note': _blankToNull(note),
        },
      );
      return id;
    });
  }

  /// CANCELS what is still open of an order: nothing more is expected, and
  /// it no longer counts as "already ordered". What came stays. False when
  /// it was cancelled already, or everything has come.
  Future<bool> cancel(int orderId, {String reason = '', String? approvedBy}) =>
      _db.transaction((txn) async {
        await StockRepository.mayWrite(txn);
        final order = await _order(txn, orderId);
        if (order == null || !order.state.isOpen) return false;
        await txn.rawUpdate(
          'UPDATE purchase_orders SET cancelled_at = ?, cancel_reason = ?, '
          'cancelled_by_user_id = (SELECT user_id FROM local_state '
          'WHERE id = 1) WHERE id = ? AND cancelled_at IS NULL',
          [_ms(ShopClock.now()), _blankToNull(reason), orderId],
        );
        await AuditRepository(txn).log(
          AuditAction.orderCancel,
          entityType: 'order',
          entityId: orderId,
          details: {
            'doc': await _docNo(txn, orderId),
            'supplier': order.supplierName,
            'reason': _blankToNull(reason),
            'part': order.state == OrderState.partly ? 1 : null,
            'approved_by': approvedBy,
          },
        );
        return true;
      });

  static Future<String> _docNo(DatabaseExecutor txn, int id) async {
    final row = (await txn.query(
      'purchase_orders',
      columns: ['order_no', 'series_prefix'],
      where: 'id = ?',
      whereArgs: [id],
    ))
        .first;
    final number = row['order_no']! as int;
    return documentFileNumber(
      seriesNumberOf(number),
      shownPrefixOf(row['series_prefix'] as String?, number),
    );
  }

  // ---- Reading -------------------------------------------------------------

  static final String _head =
      'SELECT h.*, s.phone AS supplier_phone, '
      '(SELECT COUNT(*) FROM purchase_order_items o WHERE o.order_id = h.id) '
      'AS line_count, '
      '(SELECT COUNT(*) FROM purchase_order_items o WHERE o.order_id = h.id '
      'AND ${received('o')} >= o.base_qty_thousandths) AS received_lines, '
      '(SELECT COUNT(*) FROM purchase_order_items o WHERE o.order_id = h.id '
      'AND ${received('o')} > 0) AS touched_lines '
      'FROM purchase_orders h LEFT JOIN suppliers s ON s.id = h.supplier_id';

  /// The orders, newest first.
  Future<List<PurchaseOrder>> list({
    OrderFilter filter = OrderFilter.all,
    int? supplierId,
    int limit = pageSize,
    int offset = 0,
  }) async {
    final where = [
      if (supplierId != null) 'h.supplier_id = $supplierId',
      if (filter == OrderFilter.cancelled) 'h.cancelled_at IS NOT NULL',
      if (filter == OrderFilter.open)
        'h.cancelled_at IS NULL AND EXISTS (SELECT 1 '
            'FROM purchase_order_items o WHERE o.order_id = h.id '
            'AND ${received('o')} < o.base_qty_thousandths)',
    ];
    return [
      for (final row in await _db.rawQuery(
        '$_head ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
        'ORDER BY h.ordered_at DESC, h.id DESC LIMIT ? OFFSET ?',
        [limit, offset],
      ))
        PurchaseOrder.fromMap(row),
    ];
  }

  /// How many orders something is still expected of.
  Future<int> openCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM purchase_orders h '
          'WHERE h.cancelled_at IS NULL AND EXISTS (SELECT 1 '
          'FROM purchase_order_items o WHERE o.order_id = h.id '
          'AND ${received('o')} < o.base_qty_thousandths)',
        ),
      ) ??
      0;

  Future<PurchaseOrder?> order(int id) => _order(_db, id);

  static Future<PurchaseOrder?> _order(DatabaseExecutor db, int id) async {
    final rows = await db.rawQuery('$_head WHERE h.id = ?', [id]);
    if (rows.isEmpty) return null;
    return PurchaseOrder.fromMap(
      rows.first,
      items: [
        for (final row in await db.rawQuery(
          'SELECT o.*, ${_standing('o')} AS standing_id, '
          '${received('o')} AS received_thousandths '
          'FROM purchase_order_items o WHERE o.order_id = ? '
          'ORDER BY o.sort_order, o.id',
          [id],
        ))
          PurchaseOrderItem.fromMap(row),
      ],
    );
  }

  /// The purchases that brought something of an order, oldest first.
  Future<List<({int id, int purchaseNo, String? prefix, DateTime at})>>
      deliveriesOf(int orderId) async => [
            for (final row in await _db.rawQuery(
              'SELECT DISTINCT h.id, h.purchase_no, h.series_prefix, '
              'h.purchased_at FROM purchase_items t '
              'JOIN purchase_order_items o ON o.id = t.order_item_id '
              'JOIN purchases h ON h.id = t.purchase_id '
              'WHERE o.order_id = ? AND h.voided_at IS NULL '
              'ORDER BY h.purchased_at, h.id',
              [orderId],
            ))
              (
                id: row['id']! as int,
                purchaseNo: row['purchase_no']! as int,
                prefix: shownPrefixOf(
                  row['series_prefix'] as String?,
                  row['purchase_no']! as int,
                ),
                at: DateTime.fromMillisecondsSinceEpoch(
                  row['purchased_at']! as int,
                  isUtc: true,
                ),
              ),
          ];

  /// RECEIVING STARTS FROM THE ORDER: a delivery with every line that is
  /// still open, each with what is still open of it. The person corrects
  /// what really came; what is taken off the list stays open.
  /// [currencyCode] is used when the order has no prices.
  Future<PurchaseDraft> draftToReceive(
    int orderId, {
    required String currencyCode,
  }) async {
    final order = await _order(_db, orderId);
    if (order == null) throw const PurchaseException(PurchaseBlocker.gone);
    final lines = <PurchaseLine>[];
    for (final item in order.items) {
      final open = item.openThousandths;
      if (item.standingId == null || open <= 0) continue;
      final product = (await _db.query(
        'products',
        where: 'id = ?',
        whereArgs: [item.standingId],
      ))
          .firstOrNull;
      if (product == null) continue;
      final factor = item.packageFactorThousandths;
      // What is left in whole packages, else by the piece.
      final whole = factor != null && open % factor == 0;
      lines.add(
        PurchaseLine(
          productId: item.standingId!,
          name: product['name']! as String,
          code: product['code'] as String?,
          kind: ProductKind.fromDb(product['kind']! as String),
          fromCodeStock: product['sold_from_code_stock'] == 1,
          packageId: whole && item.standingId == item.productId
              ? item.packageId
              : null,
          packageFactorThousandths: whole ? factor : null,
          unitName: factor == null || whole
              ? item.unitName
              : item.baseUnitName ?? item.unitName,
          baseUnitName: item.baseUnitName,
          qtyThousandths: whole ? open ~/ factor * 1000 : open,
          priceMinor: factor == null || whole ? item.unitPriceMinor : null,
          orderItemId: item.id,
        ),
      );
    }
    return PurchaseDraft(
      supplierId: order.supplierId,
      currencyCode: order.currencyCode ?? currencyCode,
      lines: lines,
    );
  }
}
