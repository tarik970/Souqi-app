import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/l10n/languages.dart';
import '../../core/utils/barcode.dart';
import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/currency.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/pricing.dart' show maxPackagesPerProduct;
import '../../domain/models/product.dart';
import '../../domain/models/product_import.dart';
import '../../domain/models/profit.dart' show ProductCost;
import '../../domain/models/purchase.dart' show minorOfE6;
import '../../domain/models/unit.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../sync/product_revival.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'product_group_repository.dart';
import 'product_repository.dart';
import 'stock_ledger.dart';
import 'supplier_merge_repository.dart';

/// PRODUCTS FROM AN EXCEL FILE (app 2.0.6, design Q20), on the main device.
///
/// A SALE NEVER WAITS FOR IT: the checked rows are first kept in
/// `import_rows`, then imported [_perStep] at a time, each step in a
/// transaction of its own. Every row that went through keeps WHAT IT CHANGED,
/// so an import that was cut short — the app was closed — can go on where it
/// stopped, and a whole import can be taken back.
///
/// Only the LAST import is remembered.
class ImportRepository {
  ImportRepository(this._db);

  final Database _db;

  static const int _perStep = 10;

  static const int _waiting = 0;
  static const int _done = 1;
  static const int _failed = 2;

  static int _now() => ShopClock.now().toUtc().millisecondsSinceEpoch;

  static Future<void> _mainOnly(DatabaseExecutor db) async {
    if (!await StockLedger.isMain(db)) throw const HubOnlyException();
  }

  // ---- What the shop has -----------------------------------------------------

  /// Everything a file is checked against; what it names, in [language].
  Future<ImportBook> book({String language = defaultLanguage}) async {
    final units = [
      for (final row in await _db.query(
        'units',
        orderBy: 'is_active DESC, sort_order, id',
      ))
        Unit.fromMap(row),
    ];
    final currencies = [
      for (final row in await _db.query(
        'currencies',
        orderBy: 'is_active DESC, sort_order, code',
      ))
        Currency.fromMap(row),
    ];
    final base = await _db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: const [SettingsKeys.baseCurrencyCode],
    );
    final packages = <int, List<BookPackage>>{};
    final packageCosts = <int>{};
    for (final row in await _db.query(
      'product_packages',
      orderBy: 'product_id, sort_order, id',
    )) {
      final product = row['product_id']! as int;
      if (row['cost_minor'] != null) packageCosts.add(product);
      (packages[product] ??= []).add(
        BookPackage(
          id: row['id']! as int,
          unitId: row['unit_id']! as int,
          factorThousandths: row['factor_thousandths']! as int,
          barcode: row['barcode'] as String?,
          priceMinor: row['price_minor'] as int?,
        ),
      );
    }
    final counted = <int, Set<int>>{};
    for (final row in await _db.query(
      'stock_levels',
      columns: ['product_id', 'location_id'],
      where: 'counted_at IS NOT NULL',
    )) {
      (counted[row['product_id']! as int] ??= {}).add(
        row['location_id']! as int,
      );
    }
    final products = <BookProduct>[
      for (final row in await _db.rawQuery(
        'SELECT p.id, p.name, p.name_norm, p.code, p.barcode, p.kind, '
        'p.unit_id, p.price_minor, p.currency_code, p.cost_minor, '
        'p.cost_currency_code, p.group_id, p.supplier_id, p.is_active, '
        '${StockLedger.trackedSql('p')} AS tracked, '
        'c.average_e6, c.cost_currency_code AS average_currency '
        'FROM products p LEFT JOIN stock_costs c ON c.product_id = p.id '
        'ORDER BY p.is_active, p.id DESC',
      ))
        BookProduct(
          id: row['id']! as int,
          name: row['name']! as String,
          nameNorm: row['name_norm']! as String,
          code: row['code'] as String?,
          barcode: row['barcode'] as String?,
          unitId: row['unit_id'] as int?,
          priceMinor: row['price_minor']! as int,
          currencyCode: row['currency_code']! as String,
          costMinor: switch (row['average_e6']) {
            final int e6 => minorOfE6(e6),
            _ => row['cost_minor'] as int?,
          },
          costCurrencyCode: (row['average_e6'] == null
              ? row['cost_currency_code']
              : row['average_currency']) as String?,
          groupId: row['group_id'] as int?,
          supplierId: row['supplier_id'] as int?,
          isGoods: row['kind'] == ProductKind.goods.db,
          keepsStock: row['tracked'] == 1,
          isActive: row['is_active'] == 1,
          packages: packages[row['id']] ?? const [],
          countedAt: counted[row['id']] ?? const {},
          hasPackageCosts: packageCosts.contains(row['id']),
        ),
    ];
    final unitIds = <String, int>{};
    for (final unit in units) {
      for (final language in supportedLanguages) {
        unitIds.putIfAbsent(
          normalizeName(unit.nameFor(language)),
          () => unit.id!,
        );
      }
    }
    final money = <String, String>{};
    for (final name in <String Function(Currency)>[
      (c) => c.code,
      (c) => c.symbol,
      for (final language in supportedLanguages) (c) => c.nameFor(language),
    ]) {
      for (final currency in currencies) {
        final norm = normalizeName(name(currency));
        if (norm.isNotEmpty) money.putIfAbsent(norm, () => currency.code);
      }
    }
    return ImportBook(
      products: products,
      units: unitIds,
      unitNames: {
        for (final unit in units) unit.id!: unit.nameFor(language),
      },
      defaultUnitId: (units.where((unit) => unit.isActive).toList()
            ..sort((a, b) => _isPiece(b) - _isPiece(a)))
          .firstOrNull
          ?.id,
      currencies: money,
      decimals: {for (final c in currencies) c.code: c.decimalPlaces},
      baseCurrency: base.firstOrNull?['value'] as String? ??
          currencies.first.code,
      groups: {
        for (final row in await _db.query(
          'product_groups',
          columns: ['id', 'name_norm'],
          orderBy: 'is_active, id DESC',
        ))
          row['name_norm']! as String: row['id']! as int,
      },
      suppliers: await _suppliers(_db),
    );
  }

  static int _isPiece(Unit unit) =>
      unit.nameEn.trim().toLowerCase() == 'piece' ? 1 : 0;

  /// `name_norm` → id; a supplier that was merged into another is that one.
  static Future<Map<String, int>> _suppliers(DatabaseExecutor db) async {
    final rows = await db.query(
      'suppliers',
      columns: ['id', 'uuid', 'name_norm', 'is_active'],
      where: 'is_cash = 0',
      orderBy: 'is_active, id DESC',
    );
    final byUuid = {
      for (final row in rows) SyncSchema.uuidText(row['uuid']): row['id']! as int,
    };
    final out = <String, int>{};
    for (final row in rows) {
      var id = row['id']! as int;
      if (row['is_active'] == 0) {
        id = byUuid[await SupplierMergeRepository.keptOf(
              db,
              SyncSchema.uuidText(row['uuid']),
            )] ??
            id;
      }
      out[row['name_norm']! as String] = id;
    }
    return out;
  }

  // ---- The run ---------------------------------------------------------------

  /// The last import; null when there was none, or it was taken back.
  Future<ImportRun?> last() async {
    final rows = await _db.rawQuery(
      'SELECT r.*, (SELECT COUNT(*) FROM import_rows w WHERE w.run_id = r.id '
      'AND w.status <> $_waiting) AS through FROM import_runs r '
      "WHERE r.status IN ('RUNNING', 'DONE', 'UNDOING') "
      'ORDER BY r.id DESC LIMIT 1',
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final record = _json(row['record']);
    return ImportRun(
      id: row['id']! as int,
      fileName: row['file_name']! as String,
      status: ImportStatus.fromDb(row['status']),
      rows: row['row_count']! as int,
      done: row['through']! as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at']! as int,
        isUtc: true,
      ),
      created: record['created'] as int? ?? 0,
      updated: record['updated'] as int? ?? 0,
      counted: record['counted'] as int? ?? 0,
      failed: record['failed'] as int? ?? 0,
    );
  }

  /// KEEPS what [check] found and [options] takes of it, ready to be imported
  /// by [resume]. Returns the id of the run. The import before this one can no
  /// longer be taken back.
  Future<int> prepare(
    ImportCheck check, {
    required ImportOptions options,
    required String fileName,
  }) async {
    await _mainOnly(_db);
    final rows = [
      for (final row in check.rows)
        if (options.takes(row.kind)) row,
    ];
    // (Bit by bit as well: the rows of the last import may be thousands.)
    await _forget();
    final id = await _db.transaction((txn) => txn.insert('import_runs', {
          'file_name': fileName,
          // Not to be seen before all of its rows are there.
          'status': 'STAGING',
          'options': jsonEncode({
            'create': options.create ? 1 : 0,
            'update': options.update ? 1 : 0,
          }),
          'row_count': rows.length,
          'created_at': _now(),
        }));
    const chunk = 200;
    for (var at = 0; at < rows.length; at += chunk) {
      await _db.transaction((txn) async {
        final batch = txn.batch();
        for (final row in rows.skip(at).take(chunk)) {
          batch.insert('import_rows', {
            'run_id': id,
            'row_no': row.number,
            'status': _waiting,
            'content': jsonEncode({
              ...row.values.toJson(),
              if (row.switchesOn) 'on': 1,
            }),
          });
        }
        await batch.commit(noResult: true);
      });
    }
    await _db.update(
      'import_runs',
      {'status': ImportStatus.running.db},
      where: 'id = ?',
      whereArgs: [id],
    );
    return id;
  }

  Future<void> _forget() async {
    while (await _db.rawDelete(
          'DELETE FROM import_rows WHERE run_id = '
          '(SELECT MIN(run_id) FROM import_rows) AND row_no IN '
          '(SELECT row_no FROM import_rows WHERE run_id = '
          '(SELECT MIN(run_id) FROM import_rows) LIMIT 500)',
        ) >
        0) {}
    await _db.delete('import_runs');
  }

  static Map<String, Object?> _json(Object? text) => text is String
      ? (jsonDecode(text) as Map).cast<String, Object?>()
      : <String, Object?>{};

  Future<Map<String, Object?>?> _run(DatabaseExecutor db, int id) async =>
      (await db.query('import_runs', where: 'id = ?', whereArgs: [id]))
          .firstOrNull;

  /// IMPORTS WHAT IS WAITING of run [id], from the start or from where it
  /// stopped. [onProgress]: how many rows are through, after each step.
  /// Throws whatever a step throws; the steps before it stay, and [resume]
  /// can be called again.
  Future<void> resume(int id, {void Function(int done)? onProgress}) async {
    await _mainOnly(_db);
    while (true) {
      final through = await _db.transaction((txn) async {
        final run = await _run(txn, id);
        if (run == null || run['status'] != ImportStatus.running.db) return null;
        final rows = await txn.query(
          'import_rows',
          where: 'run_id = ? AND status = $_waiting',
          whereArgs: [id],
          orderBy: 'row_no',
          limit: _perStep,
        );
        final record = _json(run['record']);
        if (rows.isEmpty) {
          await _finish(txn, run, record);
          return null;
        }
        final step = await _Step.open(txn, record);
        for (final row in rows) {
          final what = await step.row(_json(row['content']));
          await txn.update(
            'import_rows',
            {
              'status': what == null ? _failed : _done,
              'record': what == null ? null : jsonEncode(what),
            },
            where: 'run_id = ? AND row_no = ?',
            whereArgs: [id, row['row_no']],
          );
        }
        await txn.update(
          'import_runs',
          {'record': jsonEncode(step.record)},
          where: 'id = ?',
          whereArgs: [id],
        );
        return (await txn.rawQuery(
          'SELECT COUNT(*) AS n FROM import_rows '
          'WHERE run_id = ? AND status <> $_waiting',
          [id],
        ))
            .first['n']! as int;
      });
      if (through == null) return;
      onProgress?.call(through);
    }
  }

  static Future<void> _finish(
    DatabaseExecutor txn,
    Map<String, Object?> run,
    Map<String, Object?> record,
  ) async {
    // What was sold of a deleted product finds the one that is back.
    if ((record['created'] as int? ?? 0) > 0) await ProductRevival.sweep(txn);
    await AuditRepository(txn).log(
      AuditAction.productImport,
      entityType: 'import',
      details: {
        'file': run['file_name'],
        'created': record['created'] ?? 0,
        'updated': record['updated'] ?? 0,
        'counted': _some(record['counted']),
        'failed': _some(record['failed']),
      },
    );
    await txn.update(
      'import_runs',
      {'status': ImportStatus.done.db, 'finished_at': _now()},
      where: 'id = ?',
      whereArgs: [run['id']],
    );
  }

  static Object? _some(Object? count) => count == 0 ? null : count;

  // ---- The undo --------------------------------------------------------------

  /// TAKES THE LAST IMPORT BACK, the last row first: new products are deleted
  /// — switched off, where they have stock movements or were sold —, changed
  /// ones get back what they had, where it is still what the import wrote:
  /// an undo never overwrites a newer decision. Goes on where it stopped,
  /// like [resume].
  Future<ImportUndoResult> undo(
    int id, {
    void Function(int left)? onProgress,
  }) async {
    await _mainOnly(_db);
    while (true) {
      final (left, result) = await _db.transaction((txn) async {
        final run = await _run(txn, id);
        if (run == null || run['status'] == ImportStatus.undone.db) {
          return (null, const ImportUndoResult());
        }
        final record = _json(run['record']);
        final rows = await txn.query(
          'import_rows',
          where: 'run_id = ? AND status = $_done',
          whereArgs: [id],
          orderBy: 'row_no DESC',
          limit: _perStep,
        );
        final undone = _json(record['undone'] ?? '{}');
        void one(String what) =>
            undone[what] = (undone[what] as int? ?? 0) + 1;
        for (final row in rows) {
          one(await _undoRow(txn, _json(row['record'])));
        }
        // (What is through is let go of: the undo cannot be undone.)
        for (final row in rows) {
          await txn.delete(
            'import_rows',
            where: 'run_id = ? AND row_no = ?',
            whereArgs: [id, row['row_no']],
          );
        }
        if (rows.isEmpty) {
          await _undoLists(txn, record);
          await AuditRepository(txn).log(
            AuditAction.productImportUndo,
            entityType: 'import',
            details: {
              'file': run['file_name'],
              'deleted': _some(undone['deleted']),
              'switched_off': _some(undone['off']),
              'restored': _some(undone['restored']),
              'kept': _some(undone['kept']),
            },
          );
        }
        await txn.update(
          'import_runs',
          {
            'status':
                (rows.isEmpty ? ImportStatus.undone : ImportStatus.undoing).db,
            'record': jsonEncode({...record, 'undone': jsonEncode(undone)}),
            if (rows.isEmpty) 'undone_at': _now(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        final result = ImportUndoResult(
          deleted: undone['deleted'] as int? ?? 0,
          switchedOff: undone['off'] as int? ?? 0,
          restored: undone['restored'] as int? ?? 0,
          kept: undone['kept'] as int? ?? 0,
        );
        if (rows.isEmpty) return (null, result);
        final waiting = await txn.rawQuery(
          'SELECT COUNT(*) AS n FROM import_rows '
          'WHERE run_id = ? AND status = $_done',
          [id],
        );
        return (waiting.first['n']! as int, result);
      });
      if (left == null) return result;
      onProgress?.call(left);
    }
  }

  static Future<String> _undoRow(
    DatabaseExecutor txn,
    Map<String, Object?> record,
  ) async {
    final id = record['id']! as int;
    final products = ProductRepository(txn, logs: false);
    final now = (await txn.query('products', where: 'id = ?', whereArgs: [id]))
        .firstOrNull;
    if (now == null) return 'kept'; // deleted since
    var all = true;
    final ledger = await StockLedger.open(txn);
    for (final move in (record['moves'] as List?) ?? const []) {
      final moved = await txn.query(
        'stock_movements',
        columns: ['product_id'],
        where: 'id = ?',
        whereArgs: [move],
      );
      // (Merged into another product since: its goods are that one's now.)
      if (ledger == null || moved.firstOrNull?['product_id'] != id) {
        all = false;
      } else {
        await ledger.uncount(move as int);
      }
    }
    if (record['new'] == 1) {
      return await products.delete(id) == ProductDeleteResult.deleted
          ? 'deleted'
          : 'off';
    }

    // THE PACKAGES, before the product: they may have taken its barcode.
    for (final entry in (record['packages'] as List?) ?? const []) {
      final package = (entry as Map).cast<String, Object?>();
      final there = (await txn.query(
        'product_packages',
        where: 'id = ? AND product_id = ?',
        whereArgs: [package['id'], id],
      ))
          .firstOrNull;
      final set = (package['set']! as Map).cast<String, Object?>();
      if (package['new'] == 1) {
        if (there != null && set.entries.every((e) => there[e.key] == e.value)) {
          await txn.delete(
            'product_packages',
            where: 'id = ?',
            whereArgs: [package['id']],
          );
        } else if (there != null) {
          all = false;
        }
        continue;
      }
      if (there == null) {
        all = false;
        continue;
      }
      all &= await _putBack(
        txn,
        'product_packages',
        there,
        set,
        (package['was']! as Map).cast<String, Object?>(),
        exceptPackage: package['id']! as int,
      );
    }
    all &= await _putBack(
      txn,
      'products',
      now,
      ((record['set'] as Map?) ?? const {}).cast<String, Object?>(),
      ((record['was'] as Map?) ?? const {}).cast<String, Object?>(),
    );
    if (record['set'] case final Map set when set.containsKey('cost_minor')) {
      await AverageCosts.ownCostChanged(txn, id);
      await AverageCosts.refresh(txn, productId: id);
    }
    if (record['cost'] case final Map cost) {
      final average = await AverageCosts.now(txn, id);
      if (cost['was'] != null &&
          average.averageE6 == cost['set'] &&
          average.currencyCode == cost['set_currency']) {
        await StockLedger.setCost(
          txn,
          productId: id,
          costE6: cost['was'] as int,
          currencyCode: cost['was_currency'] as String,
        );
      } else {
        all = false;
      }
    }
    return all ? 'restored' : 'kept';
  }

  /// Gives a row back the columns [was], where they still are what the import
  /// [set]. False when one of them stays.
  static Future<bool> _putBack(
    DatabaseExecutor txn,
    String table,
    Map<String, Object?> now,
    Map<String, Object?> set,
    Map<String, Object?> was, {
    int? exceptPackage,
  }) async {
    var all = true;
    final back = <String, Object?>{};
    for (final MapEntry(key: column, :value) in set.entries) {
      if (now[column] != value) {
        all = false;
        continue;
      }
      final old = was[column];
      // Given to another product meanwhile.
      if (old != null &&
          (column == 'barcode' &&
                  await _barcodeTaken(
                    txn,
                    old as String,
                    product: table == 'products' ? now['id']! as int : null,
                    package: exceptPackage,
                  ) ||
              column == 'code' &&
                  await ProductRepository(txn).isCodeTaken(
                    old as String,
                    excludeId: now['id']! as int,
                  ))) {
        all = false;
        continue;
      }
      back[column] = old;
    }
    // A cost without its currency, or the other way round, says nothing.
    if (back.containsKey('cost_minor') != back.containsKey('cost_currency_code') &&
        set.containsKey('cost_currency_code')) {
      back
        ..remove('cost_minor')
        ..remove('cost_currency_code');
      all = false;
    }
    if (back.isNotEmpty) {
      await txn.update(
        table,
        {...back, if (table == 'products') 'updated_at': _now()},
        where: 'id = ?',
        whereArgs: [now['id']],
      );
    }
    return all;
  }

  /// The groups and suppliers the import added are switched off again where
  /// nothing uses them.
  static Future<void> _undoLists(
    DatabaseExecutor txn,
    Map<String, Object?> record,
  ) async {
    for (final id in (record['groups'] as List?) ?? const []) {
      await txn.rawUpdate(
        'UPDATE product_groups SET is_active = 0 WHERE id = ? '
        'AND is_active = 1 AND NOT EXISTS (SELECT 1 FROM products p '
        'WHERE p.group_id = product_groups.id AND p.is_active = 1)',
        [id],
      );
    }
    for (final id in (record['suppliers'] as List?) ?? const []) {
      await txn.rawUpdate(
        'UPDATE suppliers SET is_active = 0 WHERE id = ? AND is_active = 1 '
        'AND NOT EXISTS (SELECT 1 FROM products p '
        'WHERE p.supplier_id = suppliers.id AND p.is_active = 1) '
        'AND NOT EXISTS (SELECT 1 FROM purchases h '
        'WHERE h.supplier_id = suppliers.id) '
        'AND NOT EXISTS (SELECT 1 FROM purchase_orders o '
        'WHERE o.supplier_id = suppliers.id) '
        'AND NOT EXISTS (SELECT 1 FROM supplier_transactions t '
        'WHERE t.supplier_id = suppliers.id)',
        [id],
      );
    }
  }

  /// Whether another product — or another package — carries [barcode].
  static Future<bool> _barcodeTaken(
    DatabaseExecutor txn,
    String barcode, {
    int? product,
    int? package,
  }) async {
    final keys = barcodeLookupKeys(barcode);
    if (keys.isEmpty) return false;
    final marks = List.filled(keys.length, '?').join(', ');
    return (await txn.rawQuery(
      'SELECT 1 FROM products WHERE barcode IN ($marks) AND id <> ? '
      'UNION ALL SELECT 1 FROM product_packages WHERE barcode IN ($marks) '
      'AND id <> ? LIMIT 1',
      [...keys, product ?? 0, ...keys, package ?? 0],
    ))
        .isNotEmpty;
  }
}

/// A few rows, in one transaction.
class _Step {
  _Step._(this._txn, this.record, this._ledger, this._suppliers, this._base);

  final DatabaseExecutor _txn;

  /// What the whole import did so far.
  final Map<String, Object?> record;
  final StockLedger? _ledger;
  final Map<String, int> _suppliers;
  final String? _base;
  final _groups = <String, int>{};

  static Future<_Step> open(
    DatabaseExecutor txn,
    Map<String, Object?> record,
  ) async {
    final base = await txn.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: const [SettingsKeys.baseCurrencyCode],
    );
    return _Step._(
      txn,
      record,
      await StockLedger.open(txn),
      await ImportRepository._suppliers(txn),
      base.firstOrNull?['value'] as String?,
    );
  }

  void _count(String what, [int by = 1]) =>
      record[what] = (record[what] as int? ?? 0) + by;

  Future<int?> _group(String? name) async {
    if (name == null) return null;
    final norm = normalizeName(name);
    if (_groups[norm] case final id?) return id;
    final there = (await _txn.query(
      'product_groups',
      columns: ['id', 'is_active'],
      where: 'name_norm = ?',
      whereArgs: [norm],
      orderBy: 'is_active DESC, id',
      limit: 1,
    ))
        .firstOrNull;
    final id = await ProductGroupRepository.createIn(_txn, name);
    if (there == null || there['is_active'] == 0) {
      record['groups'] = [...(record['groups'] as List?) ?? const [], id];
    }
    return _groups[norm] = id;
  }

  Future<int?> _supplier(String? name) async {
    if (name == null) return null;
    final norm = normalizeName(name);
    if (_suppliers[norm] case final id?) return id;
    final id = await _txn.insert('suppliers', {
      'name': name,
      'name_norm': norm,
      'currency_code': _base,
      'is_active': 1,
    });
    record['suppliers'] = [...(record['suppliers'] as List?) ?? const [], id];
    return _suppliers[norm] = id;
  }

  /// Imports one row; returns what it changed, or null — and nothing was
  /// written — when the shop has no place for it any more.
  Future<Map<String, Object?>?> row(Map<String, Object?> content) async {
    final values = ImportValues.fromJson(content);
    final before = values.productId == null
        ? null
        : (await _txn.query(
            'products',
            where: 'id = ?',
            whereArgs: [values.productId],
          ))
            .firstOrNull;
    if (!await _fits(values, before)) {
      _count('failed');
      return null;
    }
    final done = before == null
        ? await _create(values)
        : await _update(values, before, switchOn: content['on'] == 1);
    final moves = <int>[];
    final id = done['id']! as int;
    for (final MapEntry(key: place, value: counted) in values.stock.entries) {
      if (_ledger == null || !await _uncounted(id, place)) continue;
      moves.add(
        await _ledger.count(
          productId: id,
          locationId: place,
          countedThousandths: counted,
        ),
      );
    }
    if (moves.isNotEmpty) {
      done['moves'] = moves;
      _count('counted', moves.length);
    }
    _count(before == null ? 'created' : 'updated');
    return done;
  }

  Future<bool> _uncounted(int product, int place) async =>
      (await _txn.query(
        'stock_levels',
        columns: ['product_id'],
        where: 'product_id = ? AND location_id = ? AND counted_at IS NOT NULL',
        whereArgs: [product, place],
      ))
          .isEmpty &&
      (await _txn.query(
        'stock_locations',
        columns: ['id'],
        where: 'id = ? AND is_active = 1',
        whereArgs: [place],
      ))
          .isNotEmpty;

  /// The file was checked a while ago: is there still room for the row? No
  /// constraint of the database may be what finds out — it would take the
  /// rows beside it along.
  Future<bool> _fits(ImportValues values, Map<String, Object?>? before) async {
    if (values.productId != null && before == null) return false;
    final id = values.productId;
    if (values.barcode case final barcode?) {
      if (await ImportRepository._barcodeTaken(_txn, barcode, product: id)) {
        return false;
      }
    }
    if (values.code case final code?) {
      if (await ProductRepository(_txn).isCodeTaken(code, excludeId: id)) {
        return false;
      }
    }
    final packages = {
      if (id != null)
        for (final row in await _txn.query(
          'product_packages',
          where: 'product_id = ?',
          whereArgs: [id],
        ))
          row['unit_id']! as int: row,
    };
    for (final package in values.packages) {
      final there = packages[package.unitId];
      if (there == null && package.factorThousandths == null) return false;
      if (package.unitId == (before?['unit_id'] ?? values.unitId)) return false;
      if (package.barcode case final barcode?) {
        if (await ImportRepository._barcodeTaken(
          _txn,
          barcode,
          package: there?['id'] as int?,
        )) {
          return false;
        }
      }
      packages[package.unitId] = const {};
    }
    return packages.length <= maxPackagesPerProduct;
  }

  Future<Map<String, Object?>> _create(ImportValues values) async {
    final now = ImportRepository._now();
    final id = await _txn.insert('products', {
      ...ProductRepository.rowOf(
        Product(
          name: values.name!,
          code: values.code,
          barcode: values.barcode,
          kind: ProductKind.goods,
          unitId: values.unitId,
          priceMinor: values.priceMinor ?? 0,
          currencyCode: values.currencyCode!,
          costMinor: values.costMinor,
          costCurrencyCode: values.costCurrencyCode,
        ),
      ),
      'group_id': await _group(values.group),
      'supplier_id': await _supplier(values.supplier),
      'created_at': now,
      'updated_at': now,
    });
    await _packages(id, values.packages);
    return {'id': id, 'new': 1};
  }

  Future<List<Map<String, Object?>>> _packages(
    int product,
    List<ImportPackage> packages,
  ) async {
    if (packages.isEmpty) return const [];
    final there = {
      for (final row in await _txn.query(
        'product_packages',
        where: 'product_id = ?',
        whereArgs: [product],
      ))
        row['unit_id']! as int: row,
    };
    var next = 0;
    for (final row in there.values) {
      final order = row['sort_order']! as int;
      if (order >= next) next = order + 1;
    }
    final done = <Map<String, Object?>>[];
    for (final package in packages) {
      final set = {
        if (package.factorThousandths != null)
          'factor_thousandths': package.factorThousandths,
        if (package.barcode != null) 'barcode': package.barcode,
        if (package.priceMinor != null) 'price_minor': package.priceMinor,
      };
      final row = there[package.unitId];
      if (row == null) {
        final id = await _txn.insert('product_packages', {
          'product_id': product,
          'unit_id': package.unitId,
          ...set,
          'round_price': 0,
          'sort_order': next++,
          'created_at': ImportRepository._now(),
        });
        done.add({'id': id, 'new': 1, 'set': set});
        continue;
      }
      if (package.barcode != null &&
          barcodeLookupKeys(package.barcode!).contains(row['barcode'])) {
        set.remove('barcode');
      }
      // (A price of its own has nothing to round.)
      if (set.containsKey('price_minor')) set['round_price'] = 0;
      set.removeWhere((column, value) => row[column] == value);
      if (set.isEmpty) continue;
      await _txn.update(
        'product_packages',
        set,
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      done.add({
        'id': row['id'],
        'set': set,
        'was': {for (final column in set.keys) column: row[column]},
      });
    }
    return done;
  }

  Future<Map<String, Object?>> _update(
    ImportValues values,
    Map<String, Object?> before, {
    required bool switchOn,
  }) async {
    final id = before['id']! as int;
    final set = <String, Object?>{
      if (values.name != null) ...{
        'name': values.name,
        'name_norm': normalizeName(values.name!),
      },
      'code': ?values.code,
      if (values.barcode != null &&
          !barcodeLookupKeys(values.barcode!).contains(before['barcode']))
        'barcode': values.barcode,
      'price_minor': ?values.priceMinor,
      'group_id': ?await _group(values.group),
      'supplier_id': ?await _supplier(values.supplier),
      if (switchOn) 'is_active': 1,
    };
    // A product with an average: from now on it costs that (an entry of the
    // ledger, like "Correct the cost").
    Map<String, Object?>? costed;
    if (values.costMinor case final cost?) {
      final currency = values.costCurrencyCode!;
      if (await AverageCosts.has(_txn, id)) {
        final was = await AverageCosts.now(_txn, id);
        final e6 = cost * ProductCost.averageScale;
        if (was.averageE6 == null ||
            minorOfE6(was.averageE6!) != cost ||
            was.currencyCode != currency) {
          await StockLedger.setCost(
            _txn,
            productId: id,
            costE6: e6,
            currencyCode: currency,
          );
          costed = {
            'was': was.averageE6,
            'was_currency': was.currencyCode,
            'set': e6,
            'set_currency': currency,
          };
        }
      } else {
        set['cost_minor'] = cost;
        set['cost_currency_code'] = currency;
      }
    }
    // A cost and its currency are one thing, for the undo as well.
    final costChanged = set['cost_minor'] != null &&
        (set['cost_minor'] != before['cost_minor'] ||
            set['cost_currency_code'] != before['cost_currency_code']);
    set.removeWhere(
      (column, value) => column.startsWith('cost_')
          ? !costChanged
          : before[column] == value,
    );
    if (set.isNotEmpty) {
      await _txn.update(
        'products',
        {...set, 'updated_at': ImportRepository._now()},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    final packages = await _packages(id, values.packages);
    if (costChanged) {
      await AverageCosts.ownCostChanged(_txn, id);
      await AverageCosts.refresh(_txn, productId: id);
    }
    return {
      'id': id,
      if (set.isNotEmpty) ...{
        'set': set,
        'was': {for (final column in set.keys) column: before[column]},
      },
      if (packages.isNotEmpty) 'packages': packages,
      'cost': ?costed,
    };
  }
}
