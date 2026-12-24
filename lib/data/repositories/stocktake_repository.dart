import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/stocktake.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/device_repository.dart';
import '../sync/review_list.dart';
import '../sync/sync_spec.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'stock_ledger.dart';
import 'stock_repository.dart';

/// STOCKTAKES (app 2.0.2, docs/inventory-design.md §6.4): open one, count on
/// any number of devices (also offline), review and apply it on the main
/// device in ONE transaction. An applied stocktake is never changed; a wrong
/// line is counted again.
class StocktakeRepository {
  StocktakeRepository(this._db);

  final Database _db;

  /// A device not heard from for longer than this is named in the review.
  static const Duration quietAfter = Duration(minutes: 5);

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static DateTime _at(Object? ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);

  static String? _blankToNull(String? text) {
    final trimmed = text?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  // ---- Opening -----------------------------------------------------------------

  /// OPEN a stocktake of [locationId]: everything, or a part — a group, a
  /// supplier, a list of products ([part]: their uuids in hex), a shelf
  /// ([shelf]). [hideExpected]: the people who count do not see what there
  /// should be (recommended). Returns its id.
  Future<int> open({
    required String name,
    required int locationId,
    StocktakeScope scope = StocktakeScope.all,
    List<String> part = const [],
    String? shelf,
    bool hideExpected = true,
    String? note,
  }) =>
      _db.transaction((txn) async {
        await StockRepository.mayWrite(txn);
        final id = await txn.insert('stocktakes', {
          'name': name.trim(),
          'location_id': locationId,
          'scope': scope.db,
          'part': switch (scope) {
            StocktakeScope.all => null,
            StocktakeScope.shelf => jsonEncode({'shelf': shelf?.trim() ?? ''}),
            _ => jsonEncode({'ids': part}),
          },
          'hide_expected': hideExpected ? 1 : 0,
          'opened_at': _ms(ShopClock.now()),
          'note': _blankToNull(note),
        });
        await AuditRepository(txn).log(
          AuditAction.stocktakeOpen,
          entityType: 'stocktake',
          entityId: id,
          details: {
            'name': name.trim(),
            'location_name': await ActivityLog.place(txn, locationId),
            'note': _blankToNull(note),
          },
        );
        return id;
      });

  /// The uuids (text) of [ids] of [table] — products, product groups or
  /// suppliers: what a stocktake of a part keeps, so that it means the same
  /// thing on every device.
  Future<List<String>> uuidsOf(String table, Iterable<int> ids) async {
    if (!const {'products', 'product_groups', 'suppliers'}.contains(table)) {
      throw ArgumentError.value(table, 'table');
    }
    final some = ids.toSet().toList();
    if (some.isEmpty) return const [];
    return [
      for (final row in await _db.query(
        table,
        columns: ['uuid'],
        where: 'id IN (${List.filled(some.length, '?').join(', ')})',
        whereArgs: some,
      ))
        SyncSchema.uuidText(row['uuid']),
    ];
  }

  /// The names of what a stocktake of a part is about (groups, suppliers or
  /// products), as this device knows them.
  Future<List<String>> partNames(Stocktake take) async {
    final table = switch (take.scope) {
      StocktakeScope.group => 'product_groups',
      StocktakeScope.supplier => 'suppliers',
      StocktakeScope.list => 'products',
      _ => null,
    };
    if (table == null) return [?take.shelf];
    final ids = [
      for (final hex in take.part) ?SyncSchema.uuidFromText(hex),
    ];
    if (ids.isEmpty) return const [];
    return [
      for (final row in await _db.query(
        table,
        columns: ['name'],
        where: 'uuid IN (${List.filled(ids.length, '?').join(', ')})',
        whereArgs: ids,
        orderBy: 'name',
      ))
        (row['name'] as String?) ?? '',
    ];
  }

  // ---- Counting ------------------------------------------------------------------

  /// ONE COUNTED LINE: [countedThousandths] of a product, now, on this
  /// device — added to the other lines of the product. [replacesId]: a
  /// mistake this line takes the place of. [expiresAt]: the date on the
  /// packages (app 2.0.6). Refused once the stocktake is
  /// applied or cancelled HERE (one that is applied on the main device and
  /// not here yet takes the line, and the main device puts it on the review
  /// list).
  Future<int> count(
    int stocktakeId, {
    required int productId,
    required int countedThousandths,
    String? place,
    int? replacesId,
    DateTime? expiresAt,
  }) =>
      _db.transaction((txn) async {
        await StockRepository.mayWrite(txn);
        if (countedThousandths < 0) {
          throw ArgumentError.value(countedThousandths, 'countedThousandths');
        }
        final head = await txn.query(
          'stocktakes',
          columns: ['status'],
          where: 'id = ?',
          whereArgs: [stocktakeId],
          limit: 1,
        );
        if (head.isEmpty ||
            StocktakeStatus.fromDb(head.first['status']) !=
                StocktakeStatus.open) {
          throw const StocktakeException(StocktakeRefusal.closed);
        }
        final product = await txn.rawQuery(
          'SELECT p.name, u.name_ar AS unit FROM products p '
          'LEFT JOIN units u ON u.id = p.unit_id WHERE p.id = ?',
          [productId],
        );
        return txn.insert('stocktake_lines', {
          'stocktake_id': stocktakeId,
          'product_id': productId,
          'product_name':
              product.isEmpty ? '' : (product.first['name'] as String?) ?? '',
          'base_unit_name': product.isEmpty ? null : product.first['unit'],
          'counted_thousandths': countedThousandths,
          'counted_at': _ms(ShopClock.now()),
          'place': _blankToNull(place),
          'replaces_id': replacesId,
          'expires_at': expiresAt == null ? null : _ms(expiresAt),
        });
      });

  /// "COUNT AGAIN" in the review (app 2.0.5): [countedThousandths], counted
  /// now, in place of EVERYTHING the stocktake has of [productId] — whoever
  /// counted it, on however many shelves. Each line that stood is replaced:
  /// the first by the new number, the others by nothing at all, so a line
  /// of a device that has not reported yet still shows beside it ("counted
  /// by two devices"). Refused once the stocktake is over.
  Future<void> recount(
    int stocktakeId, {
    required int productId,
    required int countedThousandths,
  }) =>
      _db.transaction((txn) async {
        await StockRepository.mayWrite(txn);
        if (countedThousandths < 0) {
          throw ArgumentError.value(countedThousandths, 'countedThousandths');
        }
        final open = await txn.query(
          'stocktakes',
          columns: ['id'],
          where: "id = ? AND status = 'OPEN'",
          whereArgs: [stocktakeId],
          limit: 1,
        );
        if (open.isEmpty) {
          throw const StocktakeException(StocktakeRefusal.closed);
        }
        final standing = await txn.rawQuery(
          'SELECT l.id, l.product_name, l.base_unit_name, l.counted_at, '
          'l.expires_at '
          'FROM stocktake_lines l '
          'WHERE l.stocktake_id = ? AND l.product_id = ? AND $_standingSql '
          'ORDER BY l.id',
          [stocktakeId, productId],
        );
        if (standing.isEmpty) return;
        // One moment for all of them; never before a line it replaces (a
        // device whose clock ran ahead).
        var at = _ms(ShopClock.now());
        for (final line in standing) {
          final counted = line['counted_at']! as int;
          if (counted > at) at = counted;
        }
        // (The earliest date that was on them is still on them.)
        int? expires;
        for (final line in standing) {
          final date = line['expires_at'] as int?;
          if (date != null && (expires == null || date < expires)) {
            expires = date;
          }
        }
        for (final (index, line) in standing.indexed) {
          await txn.insert('stocktake_lines', {
            'stocktake_id': stocktakeId,
            'product_id': productId,
            'product_name': line['product_name'],
            'base_unit_name': line['base_unit_name'],
            'counted_thousandths': index == 0 ? countedThousandths : 0,
            'counted_at': at,
            'replaces_id': line['id'],
            'expires_at': index == 0 ? expires : null,
          });
        }
      });

  // ---- Reading -------------------------------------------------------------------

  static const String _standingSql =
      'NOT EXISTS (SELECT 1 FROM stocktake_lines r WHERE r.replaces_id = l.id)';

  /// Not one of the empty lines [recount] puts in place of the second,
  /// third… line of a product: they say nothing to a reader.
  static const String _saidSql =
      'NOT (l.counted_thousandths = 0 AND l.replaces_id IS NOT NULL AND '
      'EXISTS (SELECT 1 FROM stocktake_lines f '
      'WHERE f.stocktake_id = l.stocktake_id AND f.product_id = l.product_id '
      'AND f.counted_at = l.counted_at AND f.id < l.id '
      'AND f.replaces_id IS NOT NULL))';

  static Stocktake _stocktake(Map<String, Object?> row) {
    final scope = StocktakeScope.fromDb(row['scope']);
    var ids = <String>[];
    String? shelf;
    final part = row['part'];
    if (part is String && part.isNotEmpty) {
      try {
        final decoded = jsonDecode(part);
        if (decoded is Map) {
          if (decoded['ids'] case final List list) {
            ids = [for (final id in list) if (id is String) id];
          }
          if (decoded['shelf'] case final String text) shelf = text;
        }
      } on FormatException {
        // An unreadable part: everything.
      }
    }
    return Stocktake(
      id: row['id']! as int,
      uuid: SyncSchema.uuidText(row['uuid']),
      name: (row['name'] as String?) ?? '',
      locationId: row['location_id']! as int,
      scope: scope,
      part: ids,
      shelf: shelf,
      hideExpected: row['hide_expected'] != 0,
      status: StocktakeStatus.fromDb(row['status']),
      openedAt: _at(row['opened_at']),
      appliedAt: row['applied_at'] == null ? null : _at(row['applied_at']),
      note: row['note'] as String?,
      lineCount: (row['line_count'] as int?) ?? 0,
    );
  }

  /// The stocktakes, the open ones first, then the newest.
  Future<List<Stocktake>> list({bool open = false, int limit = 100}) async => [
        for (final row in await _db.rawQuery(
          'SELECT s.*, (SELECT COUNT(*) FROM stocktake_lines l '
          'WHERE l.stocktake_id = s.id AND $_standingSql AND $_saidSql) '
          'AS line_count '
          'FROM stocktakes s ${open ? "WHERE s.status = 'OPEN' " : ''}'
          "ORDER BY s.status = 'OPEN' DESC, s.opened_at DESC, s.id DESC "
          'LIMIT ?',
          [limit],
        ))
          _stocktake(row),
      ];

  Future<Stocktake?> stocktake(int id) async {
    final rows = await _db.rawQuery(
      'SELECT s.*, (SELECT COUNT(*) FROM stocktake_lines l '
      'WHERE l.stocktake_id = s.id AND $_standingSql AND $_saidSql) '
      'AS line_count FROM stocktakes s WHERE s.id = ?',
      [id],
    );
    return rows.isEmpty ? null : _stocktake(rows.first);
  }

  /// The lines of a stocktake, newest first; [productId]: of one product;
  /// [here]: only those this device counted. Replaced lines are marked.
  Future<List<StocktakeLine>> lines(
    int stocktakeId, {
    int? productId,
    bool here = false,
    int limit = 200,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT l.*, u.name AS user_name, '
      'CAST(l.device_id AS INTEGER) AS device_no, '
      'NOT $_standingSql AS replaced FROM stocktake_lines l '
      'LEFT JOIN users u ON u.id = l.created_by_user_id '
      'WHERE l.stocktake_id = ? AND $_saidSql '
      '${productId == null ? '' : 'AND l.product_id = ? '}'
      '${here ? 'AND l.device_id = ${SyncSchema.deviceSql} ' : ''}'
      'ORDER BY l.counted_at DESC, l.id DESC LIMIT ?',
      [stocktakeId, ?productId, limit],
    );
    return [
      for (final row in rows)
        StocktakeLine(
          id: row['id']! as int,
          productId: row['product_id'] as int?,
          productName: row['product_name']! as String,
          baseUnitName: row['base_unit_name'] as String?,
          countedThousandths: row['counted_thousandths']! as int,
          countedAt: _at(row['counted_at']),
          place: row['place'] as String?,
          replacesId: row['replaces_id'] as int?,
          deviceNo: (row['device_no'] as int?) ?? 0,
          userName: row['user_name'] as String?,
          replaced: row['replaced'] == 1,
          expiresAt: switch (row['expires_at']) {
            final int at => _at(at),
            _ => null,
          },
        ),
    ];
  }

  /// What the lines of one product add up to so far (the counting screen).
  Future<int> countedSoFar(int stocktakeId, int productId) async =>
      (await _db.rawQuery(
        'SELECT COALESCE(SUM(l.counted_thousandths), 0) AS n '
        'FROM stocktake_lines l WHERE l.stocktake_id = ? AND l.product_id = ? '
        'AND $_standingSql',
        [stocktakeId, productId],
      ))
          .first['n']! as int;

  /// THE PRODUCTS A STOCKTAKE IS ABOUT, as an SQL condition on `p`; null =
  /// not known in advance (a shelf: whatever is found there).
  static ({String sql, List<Object?> args})? partSql(Stocktake take) {
    final ids = [
      for (final hex in take.part)
        ?SyncSchema.uuidFromText(hex),
    ];
    final marks = List.filled(ids.isEmpty ? 1 : ids.length, '?').join(', ');
    final args = ids.isEmpty ? <Object?>[null] : ids;
    return switch (take.scope) {
      StocktakeScope.all => (sql: '1', args: const []),
      StocktakeScope.shelf => null,
      StocktakeScope.group => (
          sql: 'p.group_id IN (SELECT g.id FROM product_groups g '
              'WHERE g.uuid IN ($marks))',
          args: args,
        ),
      StocktakeScope.list => (sql: 'p.uuid IN ($marks)', args: args),
      StocktakeScope.supplier => (
          sql: '(p.supplier_id IN (SELECT s.id FROM suppliers s '
              'WHERE s.uuid IN ($marks)) OR (p.supplier_id IS NULL AND EXISTS '
              '(SELECT 1 FROM purchase_items t JOIN purchases h '
              'ON h.id = t.purchase_id WHERE t.product_id = p.id '
              'AND h.voided_at IS NULL AND h.supplier_id IN '
              '(SELECT s.id FROM suppliers s WHERE s.uuid IN ($marks)))))',
          args: [...args, ...args],
        ),
    };
  }

  /// How many products the stocktake is about (null: a shelf).
  Future<int?> size(Stocktake take) async {
    final part = partSql(take);
    if (part == null) return null;
    return (await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM products p WHERE p.is_active = 1 '
      'AND ${StockLedger.trackedSql('p')} AND ${part.sql}',
      part.args,
    ))
        .first['n']! as int;
  }

  // ---- The review (main device) ----------------------------------------------------

  /// THE REVIEW: what matches, what differs (largest value first), what two
  /// devices counted, what was sold while it was counted, what nobody
  /// counted, which devices have not been heard from. Reads; writes
  /// nothing.
  Future<StocktakeReview> review(int stocktakeId, {DateTime? now}) async {
    final take = await stocktake(stocktakeId);
    final ledger = await StockLedger.open(_db);
    if (take == null || ledger == null) return const StocktakeReview();
    final items = await _items(_db, ledger, take);
    final matches = <StocktakeItem>[];
    final differences = <StocktakeItem>[];
    for (final item in items.values) {
      (item.differenceThousandths == 0 ? matches : differences).add(item);
    }
    int size(StocktakeItem item) => (item.valueBaseMinor ?? 0).abs();
    differences.sort((a, b) {
      final by = size(b).compareTo(size(a));
      return by != 0 ? by : a.name.compareTo(b.name);
    });
    matches.sort((a, b) => a.name.compareTo(b.name));
    final missing = <StocktakeMissing>[];
    final part = partSql(take);
    if (part != null) {
      for (final row in await _db.rawQuery(
        'SELECT p.id, p.name, u.name_ar AS unit, l.qty_thousandths, '
        'l.counted_at FROM products p '
        'LEFT JOIN units u ON u.id = p.unit_id '
        'LEFT JOIN stock_levels l ON l.product_id = p.id AND l.location_id = ? '
        'WHERE p.is_active = 1 AND ${StockLedger.trackedSql('p')} '
        'AND ${part.sql} AND NOT EXISTS (SELECT 1 FROM stocktake_lines k '
        'WHERE k.stocktake_id = ? AND k.product_id = p.id) '
        'ORDER BY p.name_norm, p.id',
        [take.locationId, ...part.args, stocktakeId],
      )) {
        missing.add(
          StocktakeMissing(
            productId: row['id']! as int,
            name: row['name']! as String,
            unitName: row['unit'] as String?,
            expectedThousandths: (row['qty_thousandths'] as int?) ?? 0,
            counted: ((row['counted_at'] as int?) ?? -1) >= ledger.sinceMs,
          ),
        );
      }
    }
    final quiet = <StocktakeQuietDevice>[];
    final limit = (now ?? ShopClock.now()).subtract(quietAfter);
    final self = await _db.rawQuery('SELECT ${SyncSchema.deviceNoSql} AS n');
    for (final device in await DeviceRepository(_db).devices()) {
      if (!device.isActive || device.deviceNo == self.first['n']) continue;
      final heard = [device.lastSyncAt, device.lastSeenAt]
          .whereType<DateTime>()
          .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
      if (heard == null || heard.isBefore(limit)) {
        quiet.add(
          StocktakeQuietDevice(
            deviceNo: device.deviceNo,
            name: device.name,
            lastHeard: heard,
          ),
        );
      }
    }
    return StocktakeReview(
      matches: matches,
      differences: differences,
      twice: [
        for (final item in items.values)
          if (item.byDevice.length > 1) item,
      ],
      soldMeanwhile: [
        for (final item in items.values)
          if (item.soldMeanwhileThousandths != 0) item,
      ],
      missing: missing,
      quietDevices: quiet,
    );
  }

  /// Every counted product: its lines added up (or one device's), what the
  /// movements say there was at its last line, what moved in between.
  static Future<Map<int, StocktakeItem>> _items(
    DatabaseExecutor db,
    StockLedger ledger,
    Stocktake take, {
    StocktakeChoices choices = const StocktakeChoices(),
  }) async {
    final rows = await db.rawQuery(
      'SELECT l.product_id, l.counted_thousandths, l.counted_at, '
      'CAST(l.device_id AS INTEGER) AS device_no, p.name, u.name_ar AS unit '
      'FROM stocktake_lines l JOIN products p ON p.id = l.product_id '
      'LEFT JOIN units u ON u.id = p.unit_id '
      'WHERE l.stocktake_id = ? AND $_standingSql '
      'ORDER BY l.product_id, l.counted_at, l.id',
      [take.id],
    );
    final grouped = <int, List<Map<String, Object?>>>{};
    for (final row in rows) {
      (grouped[row['product_id']! as int] ??= []).add(row);
    }
    final costs = await ledger.costBook();
    final out = <int, StocktakeItem>{};
    for (final MapEntry(key: product, value: lines) in grouped.entries) {
      final byDevice = <int, int>{};
      for (final line in lines) {
        final device = (line['device_no'] as int?) ?? 0;
        byDevice[device] =
            (byDevice[device] ?? 0) + (line['counted_thousandths']! as int);
      }
      final keep = choices.keepDevice[product];
      final used = keep == null
          ? lines
          : [
              for (final line in lines)
                if (((line['device_no'] as int?) ?? 0) == keep) line,
            ];
      if (used.isEmpty) continue;
      final counted = used.fold<int>(
        0,
        (sum, line) => sum + (line['counted_thousandths']! as int),
      );
      final first = _at(used.first['counted_at']);
      final last = _at(used.last['counted_at']);
      final at = choices.countedBefore.contains(product) ? first : last;
      final expected = await ledger.stockAt(product, take.locationId, at);
      var meanwhile = 0;
      if (used.length > 1 && last.isAfter(first)) {
        meanwhile = (await db.rawQuery(
          'SELECT COALESCE(SUM(qty_thousandths), 0) AS n FROM stock_movements '
          'WHERE product_id = ? AND location_id = ? AND moved_at > ? '
          "AND moved_at <= ? AND type NOT IN ('OPENING', 'COUNT', 'COUNT_FIX')",
          [product, take.locationId, _ms(first), _ms(last)],
        ))
            .first['n']! as int;
      }
      final difference = counted - expected;
      out[product] = StocktakeItem(
        productId: product,
        name: lines.first['name']! as String,
        unitName: lines.first['unit'] as String?,
        countedThousandths: counted,
        expectedThousandths: expected,
        firstAt: first,
        lastAt: last,
        valueBaseMinor: difference == 0 ? 0 : costs(product, difference),
        byDevice: byDevice,
        soldMeanwhileThousandths: meanwhile,
      );
    }
    return out;
  }

  // ---- Applying (main device) -------------------------------------------------------

  /// APPLY, in one transaction: one count per product, dated at that
  /// product's own last line (or its first: "counted before" the sales in
  /// between), then the rule of a count (§6.2). What nobody counted is set
  /// to 0 when the owner chose so. Returns how many products were counted.
  /// The shop does not have to close.
  Future<int> apply(
    int stocktakeId, {
    StocktakeChoices choices = const StocktakeChoices(),
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final ledger = await StockRepository.mayWrite(txn);
        final rows = await txn.rawQuery(
          'SELECT s.*, 0 AS line_count FROM stocktakes s WHERE s.id = ?',
          [stocktakeId],
        );
        if (rows.isEmpty) throw const StocktakeException(StocktakeRefusal.closed);
        final take = _stocktake(rows.first);
        if (!take.isOpen) {
          throw const StocktakeException(StocktakeRefusal.closed);
        }
        final items = await _items(txn, ledger, take, choices: choices);
        final now = ShopClock.now();
        var zeroed = 0;
        final part = partSql(take);
        final missing = choices.missingToZero && part != null
            ? await txn.rawQuery(
                'SELECT p.id FROM products p WHERE p.is_active = 1 '
                'AND ${StockLedger.trackedSql('p')} AND ${part.sql} '
                'AND NOT EXISTS (SELECT 1 FROM stocktake_lines k '
                'WHERE k.stocktake_id = ? AND k.product_id = p.id) '
                'ORDER BY p.id',
                [...part.args, stocktakeId],
              )
            : const <Map<String, Object?>>[];
        if (items.isEmpty && missing.isEmpty) {
          throw const StocktakeException(StocktakeRefusal.empty);
        }
        final keys = <StockKey>{};
        var value = 0;
        for (final item in items.values) {
          await ledger.count(
            productId: item.productId,
            locationId: take.locationId,
            countedThousandths: item.countedThousandths,
            at: choices.countedBefore.contains(item.productId)
                ? item.firstAt
                : item.lastAt,
            stocktakeId: take.id,
          );
          keys.add(StockKey(item.productId, take.locationId));
          value += item.valueBaseMinor ?? 0;
        }
        for (final row in missing) {
          final product = row['id']! as int;
          await ledger.count(
            productId: product,
            locationId: take.locationId,
            countedThousandths: 0,
            at: now,
            stocktakeId: take.id,
          );
          keys.add(StockKey(product, take.locationId));
          zeroed++;
        }
        await ledger.settleAsMain(keys);
        await txn.update(
          'stocktakes',
          {
            'status': StocktakeStatus.applied.db,
            'applied_at': _ms(now),
          },
          where: 'id = ?',
          whereArgs: [stocktakeId],
        );
        await AuditRepository(txn).log(
          AuditAction.stocktakeApplied,
          entityType: 'stocktake',
          entityId: stocktakeId,
          details: {
            'name': take.name,
            'stocktake': take.uuid,
            'products': items.length,
            'zeroed': zeroed == 0 ? null : zeroed,
            'difference': value,
            'location': take.locationId,
            'approved_by': approvedBy,
          },
        );
        return items.length + zeroed;
      });

  /// CANCELLED: nothing it counted is applied. Its lines stay.
  Future<void> cancel(int stocktakeId, {String? approvedBy}) =>
      _db.transaction((txn) async {
        await _mainOnly(txn);
        final rows = await txn.query(
          'stocktakes',
          where: "id = ? AND status = 'OPEN'",
          whereArgs: [stocktakeId],
          limit: 1,
        );
        if (rows.isEmpty) throw const StocktakeException(StocktakeRefusal.closed);
        await txn.update(
          'stocktakes',
          {
            'status': StocktakeStatus.cancelled.db,
            'applied_at': _ms(ShopClock.now()),
          },
          where: 'id = ?',
          whereArgs: [stocktakeId],
        );
        await AuditRepository(txn).log(
          AuditAction.stocktakeCancelled,
          entityType: 'stocktake',
          entityId: stocktakeId,
          details: {
            'name': rows.first['name'],
            'stocktake': SyncSchema.uuidText(rows.first['uuid']),
            'approved_by': approvedBy,
          },
        );
      });

  static Future<void> _mainOnly(DatabaseExecutor db) async {
    if (!await StockLedger.isMain(db)) throw const HubOnlyException();
  }

  // ---- On the main device, once a device's rows are in --------------------------

  /// "COUNTED AFTER THE STOCKTAKE WAS FINISHED": lines that arrive for a
  /// stocktake applied or cancelled here — one item on the review list per
  /// stocktake while it waits for an answer. Nothing is applied by itself.
  static Future<void> afterBatch(
    DatabaseExecutor txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    // How many lines of each stocktake came in this batch: all of them
    // late, whatever the clock of the device that counted them said.
    final arrived = <String, int>{};
    for (final row in rows) {
      if (row.deleted || row.table != 'stocktake_lines') continue;
      if (row.parents['stocktake_id'] case final String take) {
        arrived[take] = (arrived[take] ?? 0) + 1;
      }
    }
    for (final MapEntry(key: take, value: count) in arrived.entries) {
      final found = await txn.query(
        'stocktakes',
        where: "uuid = ? AND status != 'OPEN'",
        whereArgs: [SyncSchema.uuidFromText(take)],
        limit: 1,
      );
      if (found.isEmpty) continue;
      if (await ReviewList.waitsForDetail(
        txn,
        AuditAction.syncLateCount,
        take,
      )) {
        continue;
      }
      final name = await txn.query(
        'devices',
        columns: ['name'],
        where: 'device_no = ?',
        whereArgs: [device],
        limit: 1,
      );
      final line = await AuditRepository(txn).log(
        AuditAction.syncLateCount,
        entityType: 'stocktake',
        entityId: found.first['id'] as int?,
        details: {
          'stocktake': take,
          'name': found.first['name'],
          'lines': count,
          'status': found.first['status'],
          'device': device,
          'device_name': name.isEmpty ? null : name.first['name'],
        },
      );
      await ReviewList.open(txn, line);
    }
  }
}
