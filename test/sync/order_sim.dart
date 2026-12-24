import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/reports/xlsx_reader.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/import_repository.dart';
import 'package:souqi/data/repositories/order_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_reports.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/domain/models/product_import.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/purchase_order.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'purchase_sim.dart';
import 'simulator.dart';

/// ORDERS, EXPIRY DATES AND THE EXCEL IMPORT IN THE CHAOS (app 2.0.6,
/// docs/inventory-design.md §11.2, §11.3, Q20): any device orders, receives
/// a part of an order, cancels one and counts goods with a date; the owner
/// imports products with opening stock on the main device — and takes the
/// whole import back, maybe rounds later, when the counters have sold them.
///
/// It throws its own dice.
class ChaosOrders {
  ChaosOrders(this.sim, this.random, this.say);

  final Sim sim;
  final Random random;
  final void Function(String line) say;

  /// How many steps of each kind did something (`SOUQI_CHAOS_STATS=1`).
  final Map<String, int> done = {};

  int _serial = 0;

  bool get wants => random.nextInt(2) == 0;

  Future<void> step(SimDevice device) async {
    final db = device.db;
    final main = identical(device, sim.hub);
    final what = switch (random.nextInt(main ? 10 : 7)) {
      0 || 1 => await _order(db),
      2 || 3 => await _receive(db),
      4 => await _cancel(db),
      5 || 6 => await _countDated(db),
      7 || 8 => await _import(db),
      _ => await _undo(db),
    };
    if (what == null) return;
    done[what] = (done[what] ?? 0) + 1;
    say('${device.name}: $what');
  }

  Future<List<Map<String, Object?>>> _some(
    Database db,
    String table,
    int most, {
    String? where,
  }) async {
    final all = await db.query(table, where: where, orderBy: 'id');
    return [
      if (all.isNotEmpty)
        for (var i = 1 + random.nextInt(most); i > 0; i--)
          all[random.nextInt(all.length)],
    ];
  }

  Future<String?> _order(Database db) async {
    if (!await PurchaseSwitch.isOn(db)) return null;
    final supplier = await _some(db, 'suppliers', 1, where: 'is_cash = 0');
    final products = await _some(db, 'products', 3);
    if (supplier.isEmpty || products.isEmpty) return null;
    final prices = random.nextBool();
    try {
      await OrderRepository(db).save(
        supplierId: supplier.first['id']! as int,
        currencyCode: prices ? 'SYP' : null,
        lines: [
          for (final product in products)
            OrderLine(
              productId: product['id']! as int,
              name: product['name']! as String,
              packageFactorThousandths: random.nextInt(3) == 0 ? 12000 : null,
              qtyThousandths: 1000 * (1 + random.nextInt(30)),
              priceMinor: prices ? 10 * (1 + random.nextInt(300)) : null,
            ),
        ],
      );
    } on PurchaseException {
      return null;
    }
    return 'orders';
  }

  Future<int?> _open(Database db) async {
    final open = await OrderRepository(db).list(filter: OrderFilter.open);
    return open.isEmpty ? null : open[random.nextInt(open.length)].id;
  }

  Future<String?> _receive(Database db) async {
    if (!await PurchaseSwitch.isOn(db)) return null;
    final id = await _open(db);
    if (id == null) return null;
    var did = false;
    await PurchaseOps.allowed(() async {
      final draft =
          await OrderRepository(db).draftToReceive(id, currencyCode: 'SYP');
      if (draft.lines.isEmpty) return;
      await PurchaseRepository(db).receive(
        draft.copyWith(
          lines: [
            for (final line in draft.lines)
              line.copyWith(
                // (Less than ordered, as much, or more.)
                qtyThousandths: random.nextBool()
                    ? line.qtyThousandths
                    : 1000 * (1 + random.nextInt(20)),
                priceMinor: () => 10 * (1 + random.nextInt(300)),
                expiresAt: () => random.nextBool() ? _day() : null,
              ),
          ],
        ),
      );
      did = true;
    });
    return did ? 'receives for an order' : null;
  }

  DateTime _day() => DateTime(2027, 1, 1 + random.nextInt(60));

  Future<String?> _cancel(Database db) async {
    if (!await PurchaseSwitch.isOn(db)) return null;
    final id = await _open(db);
    return id != null && await OrderRepository(db).cancel(id, reason: 'late')
        ? 'cancels an order'
        : null;
  }

  Future<String?> _countDated(Database db) async {
    final place = await (await StockLedger.open(db))?.sellsFrom();
    if (place == null) return null;
    final product = await _some(
      db,
      'products',
      1,
      where: StockLedger.trackedSql('products'),
    );
    if (product.isEmpty) return null;
    await StockRepository(db).count(
      productId: product.first['id']! as int,
      locationId: place,
      countedThousandths: 1000 * random.nextInt(30),
      // A second shelf now and then: only that one carries the date.
      add: random.nextInt(3) == 0,
      expiresAt: _day(),
    );
    return 'counts with a date';
  }

  Future<String?> _import(Database db) async {
    if (await StockLedger.switchedOnAt(db) == null) return null;
    final place = await (await StockLedger.open(db))?.sellsFrom();
    if (place == null) return null;
    final repository = ImportRepository(db);
    final products = ProductRepository(db);
    final there = await _some(db, 'products', 2);
    final rows = [
      const XlsxRow(1, {
        0: XlsxValue('name'),
        1: XlsxValue('price'),
        2: XlsxValue('stock'),
        3: XlsxValue('group'),
        4: XlsxValue('supplier'),
      }),
      for (var i = 0; i < 3; i++)
        XlsxRow(i + 2, {
          0: XlsxValue('Imported ${_serial++}'),
          1: XlsxValue('${1 + random.nextInt(900)}'),
          if (random.nextBool()) 2: XlsxValue('${random.nextInt(40)}'),
          if (random.nextInt(3) == 0)
            3: XlsxValue('Drinks ${random.nextInt(2)}'),
          if (random.nextInt(3) == 0)
            4: XlsxValue('Wholesaler ${random.nextInt(2)}'),
        }),
      for (final (i, product) in there.indexed)
        XlsxRow(i + 5, {
          0: XlsxValue(product['name']! as String),
          1: XlsxValue('${1 + random.nextInt(900)}'),
          2: XlsxValue('${random.nextInt(40)}'),
        }),
    ];
    final check = checkImport(
      rows,
      headers: {
        normalizeName('name'): importColumn(ImportField.name),
        normalizeName('price'): importColumn(ImportField.price),
        normalizeName('stock'): importColumn(ImportField.stock, place),
        normalizeName('group'): importColumn(ImportField.group),
        normalizeName('supplier'): importColumn(ImportField.supplier),
      },
      book: await repository.book(),
    );
    final id = await repository.prepare(
      check,
      options: const ImportOptions(),
      fileName: 'chaos.xlsx',
    );
    await repository.resume(id);
    // What is imported is something to order, too. (Only a supplier that is
    // switched on can be chosen: one merged away is not.)
    final supplier =
        await _some(db, 'suppliers', 1, where: 'is_cash = 0 AND is_active = 1');
    for (final product in await _some(db, 'products', 2)) {
      await products.setSupplier(
        product['id']! as int,
        supplier.firstOrNull?['id'] as int?,
      );
    }
    return 'imports a file';
  }

  Future<String?> _undo(Database db) async {
    final repository = ImportRepository(db);
    final last = await repository.last();
    if (last == null) return null;
    await repository.undo(last.id);
    return 'takes the import back';
  }

  // ---- The laws --------------------------------------------------------------

  static Future<String> _product(Database db, int id) async =>
      SyncSchema.uuidText((await db.query('products',
              columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
          .single['uuid']);

  /// EVERY DEVICE EXPECTS THE SAME GOODS: what is still open of every order
  /// is what was ordered less what the purchases that stand brought for it,
  /// and nothing of a cancelled one — and "expires soon" says the same
  /// everywhere.
  static Future<void> expectOrderLaw(
    SimDevice main,
    Iterable<SimDevice> others, {
    String when = '',
  }) async {
    // Added up here, not by the app's SQL.
    final db = main.db;
    final gone = {
      for (final row in await db.query('purchase_orders'))
        if (row['cancelled_at'] != null) row['id'],
    };
    final stands = {
      for (final row in await db.query('purchases'))
        if (row['voided_at'] == null) row['id'],
    };
    final came = <Object?, int>{};
    for (final row in await db.query('purchase_items')) {
      final item = row['order_item_id'];
      if (item == null || !stands.contains(row['purchase_id'])) continue;
      came[item] = (came[item] ?? 0) + (row['base_qty_thousandths']! as int);
    }
    final wanted = <String, int>{};
    for (final row in await db.query('purchase_order_items')) {
      final product = row['product_id'] as int?;
      if (gone.contains(row['order_id']) || product == null) continue;
      final open =
          (row['base_qty_thousandths']! as int) - (came[row['id']] ?? 0);
      if (open <= 0) continue;
      final id = await _product(db, product);
      wanted[id] = (wanted[id] ?? 0) + open;
    }
    final expiring = await _expiring(main);
    for (final device in [main, ...others]) {
      final open = <String, int>{
        for (final MapEntry(:key, :value)
            in (await OrderRepository(device.db).orderedOpen()).entries)
          if (value != 0) await _product(device.db, key): value,
      };
      expect(open, wanted,
          reason: '$when — ${device.name}: what is still expected');
      expect(await _expiring(device), expiring,
          reason: '$when — ${device.name}: what expires soon');
    }
  }

  static Future<Map<String, int>> _expiring(SimDevice device) async => {
        for (final line in await StockReports(device.db).expiring())
          '${await _product(device.db, line.productId)} '
              '${line.expiresAt.millisecondsSinceEpoch}': line.qtyThousandths,
      };
}
