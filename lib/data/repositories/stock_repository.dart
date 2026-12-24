import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/product.dart';
import '../../domain/models/stock.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'product_repository.dart';
import 'purchase_switch.dart';
import 'settings_repository.dart';
import 'stock_ledger.dart';

/// STOCK FOR THE SCREENS (app 2.0.0, docs/inventory-design.md §3, §4, §6.3,
/// §9.2, §11.1): the switch, the numbers, counting one product, write-offs,
/// minimum levels. Everything is read from `stock_levels` on this device and
/// written through [StockLedger]; nothing here asks another device.
class StockRepository {
  StockRepository(this._db);

  final Database _db;

  // ---- The switch ----------------------------------------------------------

  /// INVENTORY ON, from this moment. The main device (or a phone on its own)
  /// makes the place the goods are at — the shop — with the switch, and it
  /// travels with it. Nothing is counted yet: not a single product has a
  /// number until somebody counts it.
  Future<void> switchOn({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        await makeShop(txn);
        final settings = SettingsRepository(txn);
        await settings.setString(
          SettingsKeys.inventorySince,
          '${_now()}',
        );
        await settings.setString(SettingsKeys.inventoryEnabled, '1');
        await PurchaseSwitch.stockSwitched(txn, on: true);
        await AverageCosts.forgetAll(txn);
        await AverageCosts.refresh(txn);
        await _log(txn, {'inventory': 1, 'approved_by': approvedBy});
      });

  /// INVENTORY OFF: everything is hidden, nothing is deleted.
  Future<void> switchOff({String? approvedBy}) => _db.transaction((txn) async {
        await _mainOnly(txn);
        await PurchaseSwitch.stockSwitched(txn, on: false);
        await SettingsRepository(txn)
            .setString(SettingsKeys.inventoryEnabled, '0');
        await AverageCosts.forgetAll(txn);
        await AverageCosts.refresh(txn);
        await _log(txn, {'inventory': 0, 'approved_by': approvedBy});
      });

  /// The place "the shop", made when there is none. Its id is calculated
  /// from the shop's, so two devices can never make two.
  static Future<int> makeShop(DatabaseExecutor db) async {
    final there = await db.rawQuery('SELECT ${StockLedger.shopLocationSql} AS id');
    if (there.first['id'] case final int id) return id;
    final state = await db.query('local_state', columns: ['shop_id'], limit: 1);
    return db.insert('stock_locations', {
      'uuid': StockIds.shopLocation(
        state.isEmpty ? null : state.first['shop_id'] as Uint8List?,
      ),
      'kind': StockLocation.shop,
    });
  }

  /// What the sale screen does about selling more than [locationId] has.
  Future<void> setBelowZero(
    int locationId,
    BelowZero mode, {
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final changed = await txn.update(
          'stock_locations',
          {'below_zero': mode.db},
          where: 'id = ? AND below_zero != ?',
          whereArgs: [locationId, mode.db],
        );
        if (changed == 0) return;
        await _log(txn, {'below_zero': mode.db, 'approved_by': approvedBy});
      });

  /// "Other devices can receive, count and move stock" — for a shop without
  /// users.
  Future<void> setCountersStock(bool on) => _db.transaction((txn) async {
        await _mainOnly(txn);
        await SettingsRepository(txn)
            .setString(SettingsKeys.countersStock, on ? '1' : '0');
        await _log(txn, {'counters': on ? 1 : 0});
      });

  static Future<void> _mainOnly(DatabaseExecutor db) async {
    if (!await StockLedger.isMain(db)) throw const HubOnlyException();
  }

  static int _now() => ShopClock.now().toUtc().millisecondsSinceEpoch;

  static Future<void> _log(
    DatabaseExecutor db,
    Map<String, Object?> details,
  ) =>
      AuditRepository(db).log(
        AuditAction.stockSettings,
        entityType: 'settings',
        details: details,
      );

  // ---- Places --------------------------------------------------------------

  Future<List<StockLocation>> locations() async => [
        for (final row in await _db.query(
          'stock_locations',
          orderBy: "kind = 'SHOP' DESC, sort_order, id",
        ))
          StockLocation.fromMap(row),
      ];

  /// Where this device sells from; null = no place has arrived yet.
  Future<StockLocation?> here() async {
    final rows = await _db.rawQuery(
      'SELECT * FROM stock_locations WHERE id = '
      '${StockLedger.placeOfSql(SyncSchema.deviceNoSql)}',
    );
    return rows.isEmpty ? null : StockLocation.fromMap(rows.first);
  }

  /// A place by its id; null = not (yet) on this device.
  Future<StockLocation?> location(int id) async {
    final rows = await _db.query(
      'stock_locations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : StockLocation.fromMap(rows.first);
  }

  // ---- Numbers -------------------------------------------------------------

  static const String _stockColumns =
      'l.qty_thousandths AS stock_qty, l.counted_at AS stock_counted_at, '
      'l.last_sale_at AS stock_last_sale_at, '
      'r.min_thousandths AS stock_min, r.fill_to_thousandths AS stock_fill';

  static const String _stockJoins =
      'LEFT JOIN stock_levels l ON l.product_id = p.id AND l.location_id = ? '
      'LEFT JOIN stock_rules r ON r.product_id = p.id AND r.location_id = ?';

  static StockOnHand _stock(Map<String, Object?> row, int since) {
    DateTime? at(Object? ms) => ms is int
        ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
        : null;
    final counted = row['stock_counted_at'] as int?;
    return StockOnHand(
      productId: row['id']! as int,
      qtyThousandths: (row['stock_qty'] as int?) ?? 0,
      // A count from before the switch does not count any more.
      countedAt: counted != null && counted >= since ? at(counted) : null,
      lastSaleAt: at(row['stock_last_sale_at']),
      minThousandths: row['stock_min'] as int?,
      fillToThousandths: row['stock_fill'] as int?,
    );
  }

  /// What this device knows about the stock of [productIds] at [locationId]
  /// (a product that is not counted at all — a service, a card from code
  /// stock — is not in the answer). Small enough to run on every change of
  /// a cart: one lookup by key per product.
  Future<Map<int, StockOnHand>> stockOf(
    Iterable<int> productIds, {
    required int locationId,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    final ids = productIds.toSet().toList();
    if (since == null || ids.isEmpty) return const {};
    final out = <int, StockOnHand>{};
    for (var i = 0; i < ids.length; i += 400) {
      final some = ids.sublist(i, i + 400 < ids.length ? i + 400 : ids.length);
      for (final row in await _db.rawQuery(
        'SELECT p.id, $_stockColumns FROM products p $_stockJoins '
        'WHERE p.id IN (${List.filled(some.length, '?').join(', ')}) '
        'AND ${StockLedger.trackedSql('p')}',
        [locationId, locationId, ...some],
      )) {
        out[row['id']! as int] = _stock(row, since);
      }
    }
    return out;
  }

  static String _filterSql(StockFilter filter) => switch (filter) {
        StockFilter.all => '1',
        StockFilter.low => '(l.counted_at >= ? '
            'AND l.qty_thousandths <= COALESCE(r.min_thousandths, 0))',
        StockFilter.belowZero =>
          '(l.counted_at >= ? AND l.qty_thousandths < 0)',
        StockFilter.notCounted =>
          '(l.counted_at IS NULL OR l.counted_at < ?)',
      };

  /// THE STOCK LIST at [locationId]: the products on sale that are counted,
  /// by name. [query] matches a name, a short code or a barcode (a
  /// carton's too). [groupId]: one product group only (app 2.0.1; 0 = the
  /// products that are in none).
  Future<List<StockItem>> list({
    required int locationId,
    StockFilter filter = StockFilter.all,
    String query = '',
    int? groupId,
    int limit = 100,
    int offset = 0,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const [];
    final text = query.trim();
    final name = normalizeName(text);
    final codes = barcodeLookupKeys(text);
    final marks = List.filled(codes.length, '?').join(', ');
    final search = text.isEmpty
        ? ''
        : "AND (p.code = ? ${name.isEmpty ? '' : "OR p.name_norm LIKE ? ESCAPE '!' "}"
            '${codes.isEmpty ? '' : 'OR p.barcode IN ($marks) OR EXISTS '
                '(SELECT 1 FROM product_packages k WHERE k.product_id = p.id '
                'AND k.barcode IN ($marks))'}) ';
    final rows = await _db.rawQuery(
      'SELECT p.*, $_stockColumns FROM products p $_stockJoins '
      'WHERE p.is_active = 1 AND ${StockLedger.trackedSql('p')} '
      'AND ${_filterSql(filter)} ${_groupSql(groupId)}$search'
      'ORDER BY p.name_norm, p.id LIMIT ? OFFSET ?',
      [
        locationId,
        locationId,
        if (filter != StockFilter.all) since,
        if (text.isNotEmpty) ...[
          normalizeCode(text),
          if (name.isNotEmpty)
            '%${name.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_')}%',
          ...codes,
          ...codes,
        ],
        limit,
        offset,
      ],
    );
    return [
      for (final row in rows)
        StockItem(product: Product.fromMap(row), stock: _stock(row, since)),
    ];
  }

  /// (A number of ours, written into the statement.)
  static String _groupSql(int? groupId) => switch (groupId) {
        null => '',
        ProductRepository.withoutGroup => 'AND p.group_id IS NULL ',
        final id => 'AND p.group_id = $id ',
      };

  /// "312 of 1,840 counted", how many are low, how many below zero — of
  /// everything, or of one group.
  Future<StockProgress> progress({
    required int locationId,
    int? groupId,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const StockProgress();
    final row = (await _db.rawQuery(
      'SELECT COUNT(*) AS products, '
      'COALESCE(SUM(l.counted_at >= ?), 0) AS counted, '
      'COALESCE(SUM(l.counted_at >= ? '
      'AND l.qty_thousandths <= COALESCE(r.min_thousandths, 0)), 0) AS low, '
      'COALESCE(SUM(l.counted_at >= ? AND l.qty_thousandths < 0), 0) AS below '
      'FROM products p $_stockJoins '
      'WHERE p.is_active = 1 ${_groupSql(groupId)}'
      'AND ${StockLedger.trackedSql('p')}',
      [since, since, since, locationId, locationId],
    ))
        .first;
    return StockProgress(
      products: row['products']! as int,
      counted: row['counted']! as int,
      low: row['low']! as int,
      belowZero: row['below']! as int,
    );
  }

  /// How many products are low at [locationId] — the home card; read from
  /// the numbers alone.
  Future<int> lowCount({required int locationId}) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return 0;
    return Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT COUNT(*) FROM stock_levels l '
            'JOIN products p ON p.id = l.product_id '
            'LEFT JOIN stock_rules r ON r.product_id = l.product_id '
            'AND r.location_id = l.location_id '
            'WHERE l.location_id = ? AND ${_filterSql(StockFilter.low)} '
            'AND p.is_active = 1 AND ${StockLedger.trackedSql('p')}',
            [locationId, since],
          ),
        ) ??
        0;
  }

  /// THE HISTORY of a product at a place, newest first, each line with the
  /// stock after it.
  Future<List<StockMovement>> history({
    required int productId,
    required int locationId,
    int limit = 50,
  }) async {
    final level = await _db.query(
      'stock_levels',
      columns: ['qty_thousandths'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, locationId],
    );
    var after = level.isEmpty ? 0 : level.first['qty_thousandths']! as int;
    final cut = await StockLedger.cutMs(_db);
    final rows = await _db.rawQuery(
      'SELECT m.*, u.name AS user_name, '
      '(SELECT 1 FROM stock_movements b WHERE b.reverses_id = m.id) '
      'AS reversed, (SELECT 1 FROM stock_movements o '
      "WHERE o.id = m.reverses_id AND o.type IN ('OPENING', 'COUNT')) "
      'AS undoes_count FROM stock_movements m '
      'LEFT JOIN users u ON u.id = m.created_by_user_id '
      'WHERE m.product_id = ? AND m.location_id = ? '
      'ORDER BY m.moved_at DESC, m.uuid DESC LIMIT ?',
      [productId, locationId, limit],
    );
    final out = <StockMovement>[];
    for (final row in rows) {
      final qty = row['qty_thousandths']! as int;
      out.add(
        StockMovement(
          id: row['id']! as int,
          type: StockMovementType.fromDb(row['type']),
          movedAt: DateTime.fromMillisecondsSinceEpoch(
            row['moved_at']! as int,
            isUtc: true,
          ),
          qtyThousandths: qty,
          locationId: row['location_id'] as int?,
          baseUnitName: row['base_unit_name'] as String?,
          countedThousandths: row['counted_thousandths'] as int?,
          valueBaseMinor: row['value_base_minor'] as int?,
          reason: WriteOffReason.fromDb(row['reason']),
          note: row['note'] as String?,
          docNo: row['doc_no'] as String?,
          invoiceId: row['invoice_id'] as int?,
          returnId: row['return_id'] as int?,
          reversed: row['reversed'] == 1,
          undoesCount: row['undoes_count'] == 1,
          userName: row['user_name'] as String?,
          // (The sales between the lines of an archived year are gone.)
          runningThousandths: (row['moved_at']! as int) < cut ? null : after,
        ),
      );
      after -= qty;
    }
    return out;
  }

  // ---- What a person does ----------------------------------------------------

  /// The ledger of a shop that keeps stock; a counter of a shop without
  /// users that was told not to receive, count and move it is refused.
  static Future<StockLedger> mayWrite(DatabaseExecutor txn) async {
    final ledger = await StockLedger.open(txn);
    if (ledger == null) throw StateError('inventory is off');
    if (!await StockLedger.isMain(txn)) {
      final stored = await txn.rawQuery(
        'SELECT (SELECT value FROM settings WHERE key = ?) AS allowed, '
        '(SELECT COUNT(*) FROM users WHERE removed_at IS NULL) AS users',
        [SettingsKeys.countersStock],
      );
      if (stored.first['allowed'] == '0' && stored.first['users'] == 0) {
        throw const HubOnlyException();
      }
    }
    return ledger;
  }

  /// "I COUNTED [countedThousandths]" — at once, on any device. [add]: on
  /// top of what there is (a second shelf), worked out in the same
  /// transaction, so that a sale in between is not lost. Returns what the
  /// stock is now.
  Future<int> count({
    required int productId,
    required int locationId,
    required int countedThousandths,
    bool add = false,
    String? note,
    DateTime? expiresAt,
  }) =>
      _db.transaction(
        (txn) => countIn(
          txn,
          productId: productId,
          locationId: locationId,
          countedThousandths: countedThousandths,
          add: add,
          note: note,
          expiresAt: expiresAt,
        ),
      );

  /// [count] inside a transaction of the caller's. [at]: when it was counted
  /// — for papers that belong together and are dated one after another.
  static Future<int> countIn(
    DatabaseExecutor txn, {
    required int productId,
    required int locationId,
    required int countedThousandths,
    bool add = false,
    String? note,
    DateTime? expiresAt,
    DateTime? at,
  }) async {
    final ledger = await mayWrite(txn);
    var total = countedThousandths;
    final there = await txn.query(
      'stock_levels',
      columns: ['qty_thousandths'],
      where: 'product_id = ? AND location_id = ?',
      whereArgs: [productId, locationId],
    );
    if (add) {
      if (there.isNotEmpty) {
        total += there.first['qty_thousandths']! as int;
      }
      // (More sold than there was, and then found: never below none.)
      if (total < 0) total = 0;
    }
    await ledger.count(
      productId: productId,
      locationId: locationId,
      countedThousandths: total,
      at: at,
      note: note,
      expiresAt: countedThousandths > 0 ? expiresAt : null,
      // (Of a second shelf only what stands on it has the date.)
      datedThousandths: add ? countedThousandths : null,
    );
    final product = (await txn.rawQuery(
      'SELECT p.name, u.name_ar, u.name_en FROM products p '
      'LEFT JOIN units u ON u.id = p.unit_id WHERE p.id = ?',
      [productId],
    ))
        .firstOrNull;
    await AuditRepository(txn).log(
      AuditAction.stockCount,
      entityType: 'product',
      entityId: productId,
      productName: product?['name'] as String?,
      details: {
        'qty_from': there.firstOrNull?['qty_thousandths'],
        'qty_to': total,
        'unit': product?['name_ar'],
        'unit_en': product?['name_en'],
        'location_name': await ActivityLog.place(txn, locationId),
        'note': _said(note),
      },
    );
    return total;
  }

  static String? _said(String? note) {
    final text = note?.trim() ?? '';
    return text.isEmpty ? null : text;
  }

  Future<void> writeOff({
    required int productId,
    required int locationId,
    required int qtyThousandths,
    required WriteOffReason reason,
    String? note,
    String? approvedBy,
  }) =>
      _db.transaction(
        (txn) => writeOffIn(
          txn,
          productId: productId,
          locationId: locationId,
          qtyThousandths: qtyThousandths,
          reason: reason,
          note: note,
          approvedBy: approvedBy,
        ),
      );

  /// [writeOff] inside a transaction of the caller's.
  static Future<void> writeOffIn(
    DatabaseExecutor txn, {
    required int productId,
    required int locationId,
    required int qtyThousandths,
    required WriteOffReason reason,
    String? note,
    String? approvedBy,
    DateTime? at,
  }) async {
    final ledger = await mayWrite(txn);
    final id = await ledger.writeOff(
      productId: productId,
      locationId: locationId,
      qtyThousandths: qtyThousandths,
      reason: reason,
      note: note,
      at: at,
    );
    await _logMovement(txn, AuditAction.stockWriteOff, id, approvedBy);
  }

  /// Takes a write-off back. False when it was already.
  Future<bool> cancelWriteOff(int movementId, {String? approvedBy}) =>
      _db.transaction((txn) async {
        final ledger = await mayWrite(txn);
        if (!await ledger.cancelWriteOff(movementId)) return false;
        await _logMovement(
          txn,
          AuditAction.stockWriteOffCancel,
          movementId,
          approvedBy,
        );
        return true;
      });

  static Future<void> _logMovement(
    DatabaseExecutor txn,
    AuditAction action,
    int movementId,
    String? approvedBy,
  ) async {
    final row = (await txn.rawQuery(
      'SELECT m.*, p.name AS product_name, u.name_ar, u.name_en '
      'FROM stock_movements m LEFT JOIN products p ON p.id = m.product_id '
      'LEFT JOIN units u ON u.id = p.unit_id WHERE m.id = ?',
      [movementId],
    ))
        .first;
    await AuditRepository(txn).log(
      action,
      productId: row['product_id'] as int?,
      productName: row['product_name'] as String?,
      entityType: 'stock',
      entityId: movementId,
      details: {
        'qty': (row['qty_thousandths']! as int).abs(),
        'unit': row['name_ar'],
        'unit_en': row['name_en'],
        'reason': row['reason'],
        'note': row['note'],
        'approved_by': approvedBy,
      },
    );
  }

  /// "EVERYTHING THAT IS NOT COUNTED IS 0" — a new shop, or the end of an
  /// opening count: in steps of [block] products, so that a sale never
  /// waits for more than one of them. Main device only. How many products.
  Future<int> restIsZero({
    required int locationId,
    int block = 200,
    String? approvedBy,
  }) async {
    await _mainOnly(_db);
    var done = 0;
    while (true) {
      final some = await _db.transaction((txn) async {
        final ledger = await mayWrite(txn);
        final rows = await txn.rawQuery(
          'SELECT p.id FROM products p '
          'LEFT JOIN stock_levels l ON l.product_id = p.id '
          'AND l.location_id = ? '
          'WHERE p.is_active = 1 AND ${StockLedger.trackedSql('p')} '
          'AND ${_filterSql(StockFilter.notCounted)} ORDER BY p.id LIMIT ?',
          [locationId, ledger.sinceMs, block],
        );
        for (final row in rows) {
          await ledger.count(
            productId: row['id']! as int,
            locationId: locationId,
            countedThousandths: 0,
          );
        }
        return rows.length;
      });
      done += some;
      if (some < block) break;
    }
    if (done > 0) {
      await AuditRepository(_db).log(
        AuditAction.stockRestZero,
        entityType: 'settings',
        details: {'products': done, 'approved_by': approvedBy},
      );
    }
    return done;
  }

  /// "Warn at or under [minThousandths]" of a product at a place; null takes
  /// the rule away. [fillToThousandths]: how much the shop wants there when
  /// it orders (app 2.0.6; not given = it stays what it is, null = worked out
  /// from the sales). Main device only.
  Future<void> setMinimum({
    required int productId,
    required int locationId,
    required int? minThousandths,
    int? Function()? fillToThousandths,
  }) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        const where = 'product_id = ? AND location_id = ?';
        final args = [productId, locationId];
        final there =
            await txn.query('stock_rules', where: where, whereArgs: args);
        final was = there.firstOrNull?['min_thousandths'];
        final filled = there.firstOrNull?['fill_to_thousandths'] as int?;
        final fill =
            fillToThousandths == null ? filled : fillToThousandths();
        if (was != minThousandths || filled != fill) {
          await AuditRepository(txn).log(
            AuditAction.productEdit,
            entityType: 'product',
            entityId: productId,
            details: {
              'changes': {
                if (was != minThousandths)
                  'min_thousandths': [was, minThousandths],
                if (filled != fill) 'fill_to_thousandths': [filled, fill],
              },
              'location_name': await ActivityLog.place(txn, locationId),
            },
          );
        }
        if (there.isEmpty) {
          if (minThousandths == null && fill == null) return;
          await txn.insert('stock_rules', {
            'product_id': productId,
            'location_id': locationId,
            'min_thousandths': minThousandths,
            'fill_to_thousandths': fill,
          });
        } else if (minThousandths == null && fill == null) {
          await txn.delete('stock_rules', where: where, whereArgs: args);
        } else {
          await txn.update(
            'stock_rules',
            {
              'min_thousandths': minThousandths,
              'fill_to_thousandths': fill,
            },
            where: where,
            whereArgs: args,
          );
        }
      });

  /// Whether a product is counted: null = by its kind (goods yes, services
  /// no).
  Future<bool?> trackingOf(int productId) async {
    final rows = await _db.query(
      'products',
      columns: ['track_stock'],
      where: 'id = ?',
      whereArgs: [productId],
    );
    final value = rows.isEmpty ? null : rows.first['track_stock'] as int?;
    return value == null ? null : value == 1;
  }

  Future<void> setTracking(int productId, {required bool? tracked}) =>
      _db.transaction((txn) async {
        final before = await ActivityLog.row(txn, 'products', productId);
        await txn.update(
          'products',
          {'track_stock': tracked == null ? null : (tracked ? 1 : 0)},
          where: tracked == null
              ? 'id = ? AND track_stock IS NOT NULL'
              : 'id = ? AND track_stock IS NOT ?',
          whereArgs: [productId, if (tracked != null) tracked ? 1 : 0],
        );
        await ActivityLog.productChanged(txn, productId, before);
      });

  // ---- Value -----------------------------------------------------------------

  /// WHAT THE SHELVES ARE WORTH at [locationId], by the cost this device
  /// knows. Products below zero are listed apart and NOT subtracted (§19.1):
  /// they are a mistake to look at, not goods.
  Future<StockValueReport> value({
    required int locationId,
    int? groupId,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null) return const StockValueReport();
    final ledger = (await StockLedger.open(_db))!;
    final lines = <StockValueLine>[];
    final negative = <StockValueLine>[];
    var unknown = 0;
    final costs = await ledger.costBook();
    for (final row in await _db.rawQuery(
      'SELECT p.id, p.name, u.name_ar, u.name_en, l.qty_thousandths AS qty '
      'FROM stock_levels l JOIN products p ON p.id = l.product_id '
      'LEFT JOIN units u ON u.id = p.unit_id '
      'WHERE l.location_id = ? AND l.counted_at >= ? '
      'AND l.qty_thousandths != 0 ${_groupSql(groupId)}'
      'AND ${StockLedger.trackedSql('p')} '
      'ORDER BY p.name_norm, p.id',
      [locationId, since],
    )) {
      final qty = row['qty']! as int;
      final line = StockValueLine(
        productId: row['id']! as int,
        name: row['name']! as String,
        unitAr: row['name_ar'] as String?,
        unitEn: row['name_en'] as String?,
        qtyThousandths: qty,
        valueBaseMinor: costs(row['id']! as int, qty),
      );
      if (qty < 0) {
        negative.add(line);
        continue;
      }
      if (line.valueBaseMinor == null) unknown++;
      lines.add(line);
    }
    lines.sort(
      (a, b) => (b.valueBaseMinor ?? -1).compareTo(a.valueBaseMinor ?? -1),
    );
    return StockValueReport(
      lines: lines,
      belowZero: negative,
      unknownCost: unknown,
    );
  }

  /// THE STOCK CHECKED AGAINST ITS COST (design §7.5): where what the goods
  /// at [locationId] are worth came from. Of the counted products whose cost
  /// is known. Null while the shop does not enter purchases.
  ///
  /// It reads every movement of them, [block] products at a time, so that a
  /// sale never waits for more than one block.
  Future<StockCostCheck?> costCheck({
    required int locationId,
    int? groupId,
    int block = 300,
  }) async {
    final since = await StockLedger.switchedOnAt(_db);
    if (since == null || await AverageCosts.since(_db) == null) return null;
    final ledger = (await StockLedger.open(_db))!;
    final costs = await ledger.costBook();
    final levels = await _db.rawQuery(
      'SELECT p.id, l.qty_thousandths AS qty FROM stock_levels l '
      'JOIN products p ON p.id = l.product_id '
      'WHERE l.location_id = ? AND l.counted_at >= ? ${_groupSql(groupId)}'
      'AND ${StockLedger.trackedSql('p')} ORDER BY p.id',
      [locationId, since],
    );
    final ids = <int>[];
    var now = 0;
    for (final row in levels) {
      final id = row['id']! as int;
      final value = costs(id, row['qty']! as int);
      if (value == null) continue;
      ids.add(id);
      now += value;
    }
    final sums = <StockMovementType?, int>{};
    for (var i = 0; i < ids.length; i += block) {
      final some =
          ids.sublist(i, i + block < ids.length ? i + block : ids.length);
      for (final row in await _db.rawQuery(
        // (An opening count that was taken back never happened.)
        "SELECT CASE WHEN m.type = 'REVERSAL' AND EXISTS (SELECT 1 "
        'FROM stock_movements c WHERE c.id = m.reverses_id '
        "AND c.type = 'OPENING') THEN 'OPENING' ELSE m.type END AS type, "
        'SUM(m.value_base_minor) AS value '
        'FROM stock_movements m WHERE m.product_id IN (${some.join(', ')}) '
        'AND m.location_id = ? GROUP BY 1',
        [locationId],
      )) {
        final type = StockMovementType.fromDb(row['type']);
        sums[type] = (sums[type] ?? 0) + ((row['value'] as int?) ?? 0);
      }
    }
    int of(List<StockMovementType> types) =>
        types.fold(0, (sum, type) => sum + (sums[type] ?? 0));
    final opening = of([StockMovementType.opening]);
    final bought = of([
      StockMovementType.purchase,
      StockMovementType.purchaseVoid,
      StockMovementType.purchaseReturn,
    ]);
    final sold = of([
      StockMovementType.sale,
      StockMovementType.saleVoid,
      StockMovementType.customerReturn,
    ]);
    final lost = of([
      StockMovementType.writeOff,
      StockMovementType.reversal,
      StockMovementType.count,
      StockMovementType.countFix,
    ]);
    final all = sums.values.fold(0, (sum, value) => sum + value);
    return StockCostCheck(
      openingBaseMinor: opening,
      purchasesBaseMinor: bought,
      salesBaseMinor: -sold,
      lossesBaseMinor: -lost,
      otherBaseMinor: all - opening - bought - sold - lost,
      nowBaseMinor: now,
    );
  }
}
