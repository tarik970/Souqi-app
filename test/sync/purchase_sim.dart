import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/average_costs.dart';
import 'package:souqi/data/repositories/product_group_repository.dart';
import 'package:souqi/data/repositories/purchase_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/supplier_merge_repository.dart';
import 'package:souqi/data/repositories/supplier_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/purchase.dart';
import 'package:souqi/domain/models/supplier.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ops_14d.dart' show SimShop;
import 'simulator.dart';
import 'stock_sim.dart';

/// PURCHASES AND SUPPLIERS IN THE SIMULATOR (app 2.0.1,
/// docs/inventory-design.md §8, §19.3): what a shop's devices do, through
/// the app's own repositories, and THE SUPPLIER-BALANCE RULE.
abstract final class SimPurchases {
  static const String kind = CorrectionClaims.purchase;

  static Future<void> switchOn(SimDevice main) async {
    if (await StockLedger.switchedOnAt(main.db) == null) {
      await SimStock.switchOn(main);
    }
    await PurchaseSwitch(main.db).on();
  }

  static Future<String> uuidOf(Database db, String table, int id) async =>
      SyncSchema.uuidText((await db.query(table,
              columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
          .single['uuid']);

  static Future<int> idOf(SimDevice device, String table, String uuid) async =>
      (await device.db.query(table,
              columns: ['id'],
              where: 'uuid = ?',
              whereArgs: [SyncSchema.uuidFromText(uuid)]))
          .single['id']! as int;

  /// A supplier made on [device]; its uuid.
  static Future<String> supplier(
    SimDevice device,
    String name, {
    String? phone,
  }) async {
    final id = await SupplierRepository(device.db)
        .save(Supplier(name: name, phone: phone));
    return uuidOf(device.db, 'suppliers', id);
  }

  /// [pieces] (product → how many) received on [device] at [price] each;
  /// the uuid of the purchase.
  static Future<String> receive(
    SimDevice device,
    String supplier,
    Map<String, int> pieces, {
    int? price = 1000,
    int paid = 0,
    String? docNo,
    DateTime? at,
  }) async {
    final id = await PurchaseRepository(device.db).receive(
      PurchaseDraft(
        supplierId: await idOf(device, 'suppliers', supplier),
        supplierDocNo: docNo,
        purchasedAt: at,
        currencyCode: 'SYP',
        lines: [
          for (final MapEntry(:key, :value) in pieces.entries)
            PurchaseLine(
              productId: await idOf(device, 'products', key),
              name: 'Product',
              qtyThousandths: value * 1000,
              priceMinor: price,
            ),
        ],
        payment: paid == 0 ? null : PurchasePayment(amountMinor: paid),
      ),
    );
    return uuidOf(device.db, 'purchases', id);
  }

  /// WHAT THE CORRECTION OF A PURCHASE DOES BEFORE ANYTHING ELSE on a
  /// counter: asks the main device for it and takes what that has. Null = go
  /// on; otherwise why not. [waiting]: the main device has only a part of it
  /// (the app then lets it be sent back from, and not voided or corrected).
  static Future<String?> claim(
    Sim sim,
    SimDevice device,
    String uuid, {
    void Function(String device)? waiting,
  }) async {
    final id = await idOf(device, 'purchases', uuid);
    if (await PurchaseRepository(device.db).needsClaim(id) == null) return null;
    final answer = await sim.ask(
      device,
      'claim',
      {'kind': kind, 'uuid': uuid},
      true,
    );
    if (answer == null) return 'offline';
    if (answer['ok'] != 1) return '${answer['why']}';
    if (answer['waiting'] case final String from) waiting?.call(from);
    await CorrectionClaims.take(device.db, kind, uuid);
    await SyncStore(device.db).write(
      SyncStore.hubLiveAt,
      DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    return null;
  }

  /// The dialog is closed: the connection is over, and what was asked for
  /// and not used is let go.
  static Future<void> end(Sim sim, SimDevice device, String uuid) async {
    await SyncStore(device.db).write(SyncStore.hubLiveAt, null);
    if (await SyncRepository(device.db).role() != DeviceRole.client) return;
    // (As `ClientRuntime.release`: one that was used is marked as made, and
    // goes when the correction is up. An earlier return of the same purchase
    // says nothing about THIS one — seed 26480.)
    if (!await CorrectionClaims.holds(device.db, kind, uuid)) return;
    await CorrectionClaims.done(device.db, kind, uuid);
    await sim.ask(device, 'release', {'kind': kind, 'uuid': uuid});
  }

  /// What is owed on [db]: "supplier currency" → minor units, added up here
  /// by other SQL than the app's.
  static Future<Map<String, int>> balances(DatabaseExecutor db) async => {
        for (final row in await db.rawQuery(
          'SELECT s.uuid, t.currency_code AS code, '
          'SUM(CASE WHEN t.direction = 1 THEN t.amount_minor '
          'ELSE -t.amount_minor END) AS owed '
          'FROM supplier_transactions t JOIN suppliers s ON s.id = t.supplier_id '
          'GROUP BY s.uuid, t.currency_code',
        ))
          if (row['owed'] != 0)
            '${SyncSchema.uuidText(row['uuid'])} ${row['code']}':
                row['owed']! as int,
      };

  /// The same as the app's own screens say it.
  static Future<Map<String, int>> _shown(Database db) async {
    final repository = SupplierRepository(db);
    return {
      for (final row in await db.query('suppliers', columns: ['id', 'uuid']))
        for (final money in await repository.balancesOf(row['id']! as int))
          if (money.minor != 0)
            '${SyncSchema.uuidText(row['uuid'])} ${money.currencyCode}':
                money.minor,
    };
  }

  /// THE GOODS AND THE MONEY OF EVERY PURCHASE, once everybody has sent and
  /// taken everything:
  ///
  ///  5. (goods law) each line brought its goods in exactly once, and took
  ///     them back when — and only when — the purchase was voided; each line
  ///     of a return took its own out once;
  ///  6. WHAT IS OWED TO EVERY SUPPLIER IS THE SAME ON EVERY DEVICE, on the
  ///     screens too, and it is what the papers say: a purchase that stands
  ///     is owed once, a voided one not at all, a return takes off its own
  ///     amount, money given back is owed again; nobody owes the built-in
  ///     "cash purchase" anything;
  ///  and the average that is kept is the one worked out from nothing.
  ///
  /// [away]: devices that are away with what they have. A purchase they have
  /// MORE of than the main device is not held to 5 and 6 yet — but it stands,
  /// and the app says that it waits for the rest (app 2.0.3, seed 27055).
  static Future<void> expectPurchaseLaw(
    SimDevice main,
    Iterable<SimDevice> others, {
    Iterable<SimDevice> away = const [],
    String when = '',
  }) async {
    final db = main.db;
    final partial = await _partial(main, away, when);
    final owed = await balances(db);
    for (final device in [main, ...others]) {
      final reason = '$when — ${device.name}';
      expect(await balances(device.db), owed,
          reason: '$reason: what is owed is what ${main.name} says');
      expect(await _shown(device.db), owed,
          reason: '$reason: the screens say what the entries add up to');
      await _expectAveragesFromNothing(device, reason);
    }

    final moved = await SimStock.movements(db);
    void wants(String id, int qty, String type, Object? paper) {
      final row = moved[id];
      expect(row, isNotNull,
          reason: '$when — the $type $id ($qty) of $paper moved no goods');
      expect((row!['qty_thousandths'], row['type']), (qty, type),
          reason: '$when — what $id of $paper moved');
    }

    for (final line in await db.rawQuery(
      'SELECT t.uuid, t.base_qty_thousandths AS qty, h.purchase_no, '
      'h.voided_at, h.id AS purchase FROM purchase_items t '
      'JOIN purchases h ON h.id = t.purchase_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE ${StockLedger.trackedSql('p')}',
    )) {
      if (partial.contains(line['purchase'])) continue;
      final came = StockIds.of(line['uuid'], StockIds.purchase);
      final back = SyncSchema.uuidText(StockIds.of(came, StockIds.cancelled));
      final qty = line['qty']! as int;
      wants(SyncSchema.uuidText(came), qty, 'PURCHASE', line['purchase_no']);
      if (line['voided_at'] == null) {
        expect(moved.containsKey(back), isFalse,
            reason: '$when — purchase ${line['purchase_no']} stands and its '
                'goods went back');
      } else {
        wants(back, -qty, 'PURCHASE_VOID', line['purchase_no']);
      }
    }
    for (final line in await db.rawQuery(
      'SELECT t.uuid, t.base_qty_thousandths AS qty, r.return_no '
      'FROM purchase_return_items t '
      'JOIN purchase_returns r ON r.id = t.purchase_return_id '
      'JOIN products p ON p.id = t.product_id '
      'WHERE ${StockLedger.trackedSql('p')}',
    )) {
      wants(
        SyncSchema.uuidText(StockIds.of(line['uuid'], StockIds.sentBack)),
        -(line['qty']! as int),
        'PURCHASE_RETURN',
        line['return_no'],
      );
    }

    // The entries of a paper are what the paper says.
    const net = 'COALESCE((SELECT SUM(t.direction * t.amount_minor) '
        'FROM supplier_transactions t '
        'LEFT JOIN supplier_transactions o ON o.id = t.reverses_id '
        // (On the account it was written on: a merge moves the paper and
        // the balance, never an entry. The transport somebody else was paid
        // is on the built-in supplier.)
        'WHERE (t.supplier_id = h.supplier_id OR t.supplier_id NOT IN '
        '(SELECT id FROM suppliers WHERE is_cash = 1)) AND ';
    for (final row in await db.rawQuery(
      'SELECT h.id, h.purchase_no, h.voided_at, h.total_minor, '
      '$net t.purchase_id = h.id AND t.purchase_return_id IS NULL '
      "AND COALESCE(o.type, t.type) = 'PURCHASE'), 0) AS owed "
      'FROM purchases h JOIN suppliers s ON s.id = h.supplier_id '
      'WHERE s.is_cash = 0',
    )) {
      if (partial.contains(row['id'])) continue;
      expect(row['owed'], row['voided_at'] == null ? row['total_minor'] : 0,
          reason: '$when — what is owed for purchase ${row['purchase_no']}');
    }
    for (final row in await db.rawQuery(
      'SELECT h.return_no, h.total_minor, h.cash_minor, '
      "$net t.purchase_return_id = h.id AND t.type = 'RETURN'), 0) "
      'AS less, '
      "$net t.purchase_return_id = h.id AND t.type = 'REFUND'), 0) AS given "
      'FROM purchase_returns h',
    )) {
      expect((row['less'], row['given']),
          (-(row['total_minor']! as int), row['cash_minor']),
          reason: '$when — the entries of purchase return ${row['return_no']}');
    }
    expect(
      await db.rawQuery(
        'SELECT reverses_id FROM supplier_transactions '
        'WHERE reverses_id IS NOT NULL GROUP BY reverses_id '
        'HAVING COUNT(*) > 1',
      ),
      isEmpty,
      reason: '$when — no entry is taken back twice',
    );
    for (final row in await db.query('suppliers', where: 'is_cash = 1')) {
      final uuid = SyncSchema.uuidText(row['uuid']);
      expect(owed.keys.where((key) => key.startsWith(uuid)), isEmpty,
          reason: '$when — what is bought for cash is paid');
    }
    // MONEY NEVER STAYS ON A SUPPLIER THAT WAS MERGED AWAY (app 2.0.5).
    for (final hex in (await _mergedNow(db)).keys) {
      final gone = await db.query('suppliers',
          where: 'uuid = ?', whereArgs: [SyncSchema.uuidFromText(hex)]);
      if (gone.isEmpty) continue;
      expect(owed.keys.where((key) => key.startsWith(hex)), isEmpty,
          reason: '$when — nothing is owed to merged supplier $hex');
      expect(gone.single['is_active'], 0,
          reason: '$when — merged supplier $hex is switched off');
      for (final table in ['purchases', 'purchase_returns', 'products']) {
        expect(
          await db.query(table,
              where: 'supplier_id = ?', whereArgs: [gone.single['id']]),
          isEmpty,
          reason: '$when — no $table of merged supplier $hex stayed behind',
        );
      }
    }
    expect(
      (await db.query('suppliers', where: 'is_cash = 1')).length,
      lessThanOrEqualTo(1),
      reason: '$when — one built-in supplier',
    );
  }

  /// MAIN DEVICE: merged supplier → the one it was merged into.
  static Future<Map<String, String>> _mergedNow(Database db) async => {
        for (final MapEntry(:key, :value) in (await SyncStore(db)
                .readPrefix(SupplierMergeRepository.mergedPrefix))
            .entries)
          key.substring(SupplierMergeRepository.mergedPrefix.length): '$value',
      };

  /// WHO IS ONE WITH WHOM: any supplier (uuid) → one name for all that were
  /// ever merged with it, by the log of the shop. A merge moves papers and
  /// balances between them, and invents or loses nothing of their sum.
  static Future<String Function(String)> oneOf(Database db) async {
    final parent = <String, String>{};
    String root(String id) {
      var at = id;
      while (parent[at] != null) {
        at = parent[at]!;
      }
      return at;
    }

    for (final line in await db.query('audit_log',
        columns: ['details'],
        where: 'action = ?',
        whereArgs: [AuditAction.supplierMerge.db])) {
      final details = jsonDecode(line['details']! as String) as Map;
      final a = root('${details['row']}');
      final b = root('${details['other']}');
      if (a != b) parent[a] = b;
    }
    return root;
  }

  static Future<bool> voidedAnyway(DatabaseExecutor db, int id) async =>
      (await db.query('audit_log',
              where: "action IN (?, ?) AND entity_type = 'purchase' "
                  'AND entity_id = ?',
              whereArgs: [
            AuditAction.purchaseVoidAnyway.db,
            AuditAction.purchaseCorrectAnyway.db,
            id,
          ]))
          .isNotEmpty;

  /// The purchases (ids on [main]) a device that is [away] has more rows of
  /// than [main]: its lines, its goods, what was owed and paid with it.
  static Future<Set<int>> _partial(
    SimDevice main,
    Iterable<SimDevice> away,
    String when,
  ) async {
    Future<Map<String, Set<String>>> parts(DatabaseExecutor db) async {
      final out = <String, Set<String>>{};
      for (final row in await db.rawQuery(
        'SELECT h.uuid AS paper, t.uuid FROM purchase_items t '
        'JOIN purchases h ON h.id = t.purchase_id '
        'UNION ALL '
        'SELECT h.uuid, m.uuid FROM stock_movements m '
        'JOIN purchase_items t ON t.id = m.purchase_item_id '
        "JOIN purchases h ON h.id = t.purchase_id WHERE m.type = 'PURCHASE' "
        'UNION ALL '
        'SELECT h.uuid, s.uuid FROM supplier_transactions s '
        'JOIN purchases h ON h.id = s.purchase_id '
        "WHERE s.type IN ('PURCHASE', 'PAYMENT')",
      )) {
        out
            .putIfAbsent(SyncSchema.uuidText(row['paper']), () => {})
            .add(SyncSchema.uuidText(row['uuid']));
      }
      return out;
    }

    final here = await parts(main.db);
    final out = <int>{};
    for (final device in away) {
      for (final MapEntry(key: paper, value: rows)
          in (await parts(device.db)).entries) {
        if ((here[paper] ?? const {}).containsAll(rows)) continue;
        final row = await SimShop.row(main, 'purchases', paper);
        if (row == null || !out.add(row['id']! as int)) continue;
        final what = '$when — purchase ${row['purchase_no']}, of which '
            '${device.name} has more';
        // ("Void anyway", app 2.0.4: the rest is taken back when it comes.)
        if (row['voided_at'] != null &&
            await voidedAnyway(main.db, row['id']! as int)) {
          continue;
        }
        expect(row['voided_at'], isNull, reason: '$what, is not voided');
        expect(
          await PurchaseRepository(main.db).waitingFor(row['id']! as int),
          isNotNull,
          reason: '$what, waits for the rest',
        );
      }
    }
    return out;
  }

  static Future<void> _expectAveragesFromNothing(
    SimDevice device,
    String reason,
  ) async {
    Future<Map<Object?, String>> kept(DatabaseExecutor db) async => {
          for (final row in await db.query('stock_costs'))
            row['product_id']: '${row['average_e6']} ${row['cost_currency_code']}',
        };
    await device.db.transaction((txn) async {
      await AverageCosts.refresh(txn);
      final before = await kept(txn);
      await AverageCosts.forgetAll(txn);
      await AverageCosts.refresh(txn);
      expect(await kept(txn), before,
          reason: '$reason: the averages are what the movements say');
    });
  }
}

/// WHAT THE PEOPLE OF A SHOP DO WITH DELIVERIES AND SUPPLIERS, AT RANDOM —
/// on any device, whether the main device can be reached or not. What needs
/// the main device's yes ([correct]) is asked for over a connection.
///
/// Each step returns what it did; null = nothing to do. A rule of the app
/// that says no is no failure.
class PurchaseOps {
  PurchaseOps(this.db, this.random, this.tag, {this.client = false});

  final Database db;
  final Random random;
  final String Function() tag;
  final bool client;

  late final List<(String, int, Future<void> Function())> steps = [
    ('goods received', 7, receive),
    ('supplier paid', 4, pay),
    ('supplier+', 3, addSupplier),
    ('supplier~', 1, editSupplier),
    ('supplier opening / adjusted', 2, adjust),
    ('supplier entry undone', 2, reverse),
    ('own purchase corrected', 2, ownCorrection),
    ('cost corrected', 1, cost),
    ('group', 2, group),
    ('products into a group', 2, assign),
    if (!client) ('purchases switch', 2, flip),
  ];

  T? _one<T>(List<T> of) => of.isEmpty ? null : of[random.nextInt(of.length)];

  Future<int?> _pick(String table, {String? where}) async =>
      _one(await db.query(table, columns: ['id'], where: where, orderBy: 'id'))
          ?['id'] as int?;

  Future<bool> get _on => PurchaseSwitch.isOn(db);

  /// [run], unless the app's own rules say no.
  static Future<void> allowed(Future<void> Function() run) async {
    try {
      await run();
    } on PurchaseException {
      // Too much, gone, returned from already…
    } on SupplierEntryException {
      // Taken back already, or it belongs to a paper.
    } on HubOnlyException {
      // Needs the main device's yes.
    }
  }

  Future<void> flip() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    if (!await _on) {
      await PurchaseSwitch(db).on();
    } else if (random.nextInt(6) == 0) {
      await PurchaseSwitch(db).off();
    } else {
      await PurchaseSwitch(db).setTaxInCost(random.nextBool());
    }
  }

  Future<void> addSupplier() async {
    if (!await _on) return;
    // Now and then one that another device may have written down as well.
    final twin = random.nextInt(4) == 0;
    await SupplierRepository(db).save(Supplier(
      name: twin ? 'Wholesaler ${random.nextInt(2)}' : 'Supplier ${tag()}',
      phone: twin && random.nextBool() ? '0933 000 ${random.nextInt(2)}' : null,
    ));
  }

  Future<void> editSupplier() async {
    if (!await _on) return;
    final id = await _pick('suppliers', where: 'is_cash = 0');
    if (id == null) return;
    final suppliers = SupplierRepository(db);
    if (random.nextInt(3) == 0) {
      final there = (await suppliers.byId(id))!;
      await suppliers.setActive(id, active: !there.isActive);
    } else {
      await suppliers.save(Supplier(
        id: id,
        name: 'Supplier ${tag()}',
        address: random.nextBool() ? 'Street ${tag()}' : null,
        deliveryDays: random.nextInt(5),
      ));
    }
  }

  Future<String> _currency() async {
    final rows = await db.query(
      'currencies',
      columns: ['code'],
      where: "code = 'SYP' OR rate_updated_at IS NOT NULL",
      orderBy: 'code',
    );
    return random.nextInt(3) > 0
        ? 'SYP'
        : (_one(rows)?['code'] as String?) ?? 'SYP';
  }

  Future<void> receive() => allowed(() async {
        if (!await _on) return;
        final supplier = await _pick('suppliers');
        if (supplier == null) return;
        final lines = <PurchaseLine>[];
        for (var i = 1 + random.nextInt(3); i > 0; i--) {
          final product = _one(await db.query(
            'products',
            columns: ['id', 'name', 'kind', 'sold_from_code_stock'],
            orderBy: 'id',
          ));
          if (product == null) return;
          final free = random.nextInt(4) == 0 ? 1000 : 0;
          final price = random.nextInt(8) == 0
              ? null
              : 10 * (1 + random.nextInt(300));
          lines.add(PurchaseLine(
            productId: product['id']! as int,
            name: product['name']! as String,
            kind: product['kind'] == 'SERVICE'
                ? ProductKind.service
                : ProductKind.goods,
            fromCodeStock: product['sold_from_code_stock'] == 1,
            packageFactorThousandths: random.nextInt(3) == 0 ? 12000 : null,
            qtyThousandths: 1000 * (1 + random.nextInt(24)),
            freeThousandths: free,
            priceMinor: price,
            shelfThousandths:
                random.nextInt(8) == 0 ? 1000 * random.nextInt(10) : null,
          ));
        }
        final draft = PurchaseDraft(
          supplierId: supplier,
          supplierDocNo: random.nextInt(3) == 0 ? 'B-${random.nextInt(4)}' : null,
          purchasedAt: random.nextInt(3) == 0
              ? DateTime.now().subtract(Duration(
                  hours: random.nextInt(200),
                  milliseconds: random.nextInt(1000),
                ))
              : null,
          currencyCode: await _currency(),
          lines: lines,
          transportMinor: random.nextInt(3) == 0 ? 10 * random.nextInt(50) : 0,
          transportElsewhere: random.nextInt(3) == 0,
          taxMinor: random.nextInt(4) == 0 ? 10 * random.nextInt(50) : 0,
          taxInCost: await PurchaseSwitch.taxInCost(db),
        );
        await PurchaseRepository(db).receive(
          await _paid(draft, share: random.nextInt(3)),
        );
      });

  /// [draft] with "paid now": nothing (0), a part (1) or all of it (2) —
  /// all of it where there is no account.
  Future<PurchaseDraft> _paid(PurchaseDraft draft, {required int share}) async {
    final total = draft.totals.totalMinor;
    final cash = (await SupplierRepository(db).byId(draft.supplierId!))!.isCash;
    final amount = cash || share == 2
        ? total
        : share == 1
            ? total ~/ 3
            : 0;
    return draft.copyWith(
      payment: () => amount == 0
          ? null
          : PurchasePayment(
              amountMinor: amount,
              fromDrawer: random.nextBool(),
            ),
    );
  }

  Future<void> pay() => allowed(() async {
        final owed = await db.rawQuery(
          'SELECT t.supplier_id, t.currency_code, '
          'SUM(t.direction * t.amount_minor) AS owed '
          'FROM supplier_transactions t '
          'JOIN suppliers s ON s.id = t.supplier_id WHERE s.is_cash = 0 '
          'GROUP BY t.supplier_id, t.currency_code '
          'HAVING SUM(t.direction * t.amount_minor) > 0 '
          'ORDER BY t.supplier_id, t.currency_code',
        );
        final debt = _one(owed);
        if (debt == null) return;
        final whole = debt['owed']! as int;
        final other = random.nextInt(5) == 0 && debt['currency_code'] != 'SYP';
        await SupplierRepository(db).pay(
          supplierId: debt['supplier_id']! as int,
          amountMinor: random.nextBool() ? whole : 1 + random.nextInt(whole),
          currencyCode: debt['currency_code']! as String,
          paidMinor: other ? 1000 * (1 + random.nextInt(50)) : null,
          paidCurrencyCode: other ? 'SYP' : null,
          fromDrawer: random.nextBool(),
        );
      });

  Future<void> adjust() => allowed(() async {
        if (!await _on) return;
        final supplier = await _pick('suppliers', where: 'is_cash = 0');
        if (supplier == null) return;
        final opening = random.nextBool();
        final amount = 100 * (1 + random.nextInt(90));
        await SupplierRepository(db).adjust(
          supplierId: supplier,
          signedMinor: random.nextInt(4) == 0 ? -amount : amount,
          currencyCode: await _currency(),
          opening: opening,
          reason: opening ? '' : 'counted ${tag()}',
        );
      });

  Future<void> reverse() => allowed(() async {
        final id = await _pick('supplier_transactions',
            where: "type IN ('PAYMENT', 'OPENING', 'ADJUSTMENT')");
        if (id == null) return;
        await SupplierRepository(db).reverse(id, reason: 'mistake ${tag()}');
      });

  Future<void> cost() async {
    if (!await _on) return;
    final product =
        await _pick('products', where: StockLedger.trackedSql('products'));
    if (product == null) return;
    await db.transaction((txn) => StockLedger.setCost(
          txn,
          productId: product,
          costE6: 1000000 * (1 + random.nextInt(900)),
          currencyCode: 'SYP',
          note: 'cost ${tag()}',
        ));
  }

  Future<void> group() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final groups = ProductGroupRepository(db);
    final id = await _pick('product_groups');
    switch (random.nextInt(4)) {
      case 0 when id != null:
        await groups.setActive(id, active: random.nextBool());
      default:
        // A name two devices may both think of.
        final name = random.nextBool()
            ? 'Drinks ${random.nextInt(2)}'
            : 'Group ${tag()}';
        if ((await groups.list(all: true)).any((g) => g.name == name)) return;
        await groups.create(name);
    }
  }

  Future<void> assign() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final group = await _pick('product_groups');
    final products = <int>{
      for (var i = 1 + random.nextInt(4); i > 0; i--) ?await _pick('products'),
    };
    if (products.isEmpty) return;
    await ProductGroupRepository(db)
        .assign(products, random.nextInt(5) == 0 ? null : group);
  }

  /// A purchase this device may correct without asking (the main device any
  /// of them; a counter one it has not sent yet).
  Future<void> ownCorrection() => allowed(() async {
        final id = await _pick('purchases', where: 'voided_at IS NULL');
        if (id != null) await correct(id);
      });

  /// Voids, corrects or returns from purchase [id]; what it did. [whole]:
  /// everything of it has arrived — otherwise only a return.
  Future<String?> correct(int id, {bool whole = true}) async {
    if (!await _on) return null;
    final purchases = PurchaseRepository(db);
    final purchase = await purchases.byId(id);
    if (purchase == null || purchase.isVoided) return null;
    final what = random.nextInt(3);
    if (!whole && what < 2) return null;
    switch (what) {
      case 0:
        await purchases.voidPurchase(id, reason: 'twice ${tag()}');
        return 'voids ${purchase.purchaseNo}';
      case 1:
        final draft = await purchases.draftToCorrect(purchase);
        if (draft.lines.isEmpty) return null;
        final changed = draft.copyWith(lines: [
          for (final line in draft.lines)
            PurchaseLine(
              productId: line.productId,
              name: line.name,
              kind: line.kind,
              fromCodeStock: line.fromCodeStock,
              packageFactorThousandths: line.packageFactorThousandths,
              qtyThousandths: 1000 * (1 + random.nextInt(12)),
              freeThousandths: line.freeThousandths,
              priceMinor: line.priceMinor ?? 10 * (1 + random.nextInt(300)),
            ),
        ]);
        await purchases.receive(
          // (Now and then the payment stays as it was: it stands.)
          !purchase.supplierIsCash &&
                  random.nextBool() &&
                  (changed.payment?.amountMinor ?? 0) <=
                      changed.totals.totalMinor
              ? changed
              : await _paid(changed, share: random.nextInt(3)),
          correctionReason: 'wrong ${tag()}',
        );
        return 'corrects ${purchase.purchaseNo}';
      default:
        final back = <int, int>{
          for (final item in purchase.items)
            if (random.nextInt(3) > 0)
              item.id: 1000 * (1 + random.nextInt(4)),
        };
        if (back.isEmpty) return null;
        final total = PurchaseRepository.returnLinesOf(purchase, back)
            .fold(0, (sum, line) => sum + (line.totalMinor ?? 0));
        await purchases.returnGoods(
          id,
          back,
          cashMinor: purchase.supplierIsCash
              ? total
              : random.nextInt(3) == 0
                  ? total ~/ 2
                  : 0,
          toDrawer: random.nextBool(),
        );
        return 'sends back of ${purchase.purchaseNo}';
    }
  }
}

/// ANY DEVICE CORRECTS ANY PURCHASE IT KNOWS, with the main device's yes,
/// and the owner answers what the main device asks about deliveries and
/// suppliers.
class ChaosPurchases {
  ChaosPurchases(this.sim, this.random, this.say);

  final Sim sim;
  final Random random;
  final void Function(String line) say;

  final SupplierBook book = SupplierBook();

  /// How many steps of each kind did something (`SOUQI_CHAOS_STATS=1`).
  final Map<String, int> done = {};

  int _serial = 0;

  Future<void> step(SimDevice device) async {
    if (device == sim.hub && random.nextBool()) {
      await _ownerAnswers();
    } else {
      await _correct(device);
    }
    await book.note(device);
  }

  Future<void> _correct(SimDevice device) async {
    final known = await device.db.query('purchases',
        columns: ['id', 'uuid'], where: 'voided_at IS NULL', orderBy: 'id');
    if (known.isEmpty) return;
    final row = known[random.nextInt(known.length)];
    final uuid = SyncSchema.uuidText(row['uuid']);
    String? rest;
    final why = await SimPurchases.claim(sim, device, uuid,
        waiting: (from) => rest = from);
    var what = why == null ? 'nothing to do' : 'not given: $why';
    if (why == null && random.nextInt(8) > 0) {
      await PurchaseOps.allowed(() async {
        final did = await PurchaseOps(
          device.db,
          random,
          () => 'p${_serial++}',
          client: device != sim.hub,
        ).correct(row['id']! as int, whole: rest == null);
        if (did != null) {
          what = did;
          final kind = did.split(' ').first;
          done[kind] = (done[kind] ?? 0) + 1;
        }
      });
    }
    await SimPurchases.end(sim, device, uuid);
    say('${device.name}: a purchase — $what');
    if (device == sim.hub) await _voidAnyway(device);
  }

  /// The owner does not wait for a device that is away (app 2.0.4). Its own
  /// random numbers: the steps of every older seed stay what they were.
  final Random _impatient = Random(4711);

  /// Whether it is voided or corrected then (app 2.0.5).
  final Random _corrects = Random(815);

  Future<void> _voidAnyway(SimDevice device) async {
    final purchases = PurchaseRepository(device.db);
    for (final row in await device.db.query('purchases',
        columns: ['id', 'purchase_no'],
        where: 'voided_at IS NULL',
        orderBy: 'id')) {
      final id = row['id']! as int;
      final missing = await purchases.voidableAnyway(id);
      if (missing == null || _impatient.nextInt(3) > 0) continue;
      // Stock or purchases switched off: the page with the button is gone.
      if (!await PurchaseSwitch.isOn(device.db)) continue;
      await PurchaseOps.allowed(() async {
        if (_corrects.nextBool()) {
          final draft = await purchases.draftToCorrect(
            (await purchases.byId(id))!,
            incomplete: true,
          );
          final paid = draft.payment?.amountMinor ?? 0;
          if (draft.lines.isNotEmpty && paid <= draft.totals.totalMinor) {
            await purchases.receive(
              draft,
              correctionReason: 'not waiting',
              anyway: true,
            );
            done['corrected anyway'] = (done['corrected anyway'] ?? 0) + 1;
            say('${device.name}: corrects purchase ${row['purchase_no']} '
                'without waiting for $missing');
            return;
          }
        }
        await purchases.voidPurchaseAnyway(id, reason: 'not waiting');
        done['anyway'] = (done['anyway'] ?? 0) + 1;
        say('${device.name}: voids purchase ${row['purchase_no']} without '
            'waiting for $missing');
      });
    }
  }

  /// Its own dice (the steps of the older seeds stay what they were): two
  /// suppliers become one, or a merge is taken back (app 2.0.5).
  final Random _merges = Random(817);

  Future<void> _ownerMerges() async {
    final db = sim.hub.db;
    final merges = SupplierMergeRepository(db);
    final open = [
      for (final row in await db.query('suppliers',
          where: 'is_cash = 0', orderBy: 'id'))
        row['id']! as int,
    ];
    if (open.length < 2 || _merges.nextInt(3) > 0) return;
    if (_merges.nextInt(3) == 0) {
      for (final id in open) {
        final into = (await merges.infoOf(id)).mergedInto;
        if (into == null || !into.undoable) continue;
        try {
          await merges.undo(id);
          done['unmerged'] = (done['unmerged'] ?? 0) + 1;
          say('the owner takes the merge of supplier $id back');
        } on SupplierMergeException catch (refused) {
          say('the owner cannot take the merge of $id back: $refused');
        }
        return;
      }
      return;
    }
    final keep = open[_merges.nextInt(open.length)];
    final merge = open[_merges.nextInt(open.length)];
    try {
      await merges.merge(keepId: keep, mergeId: merge);
      done['merged'] = (done['merged'] ?? 0) + 1;
      say('the owner merges supplier $merge into $keep');
    } on SupplierMergeException {
      // One of them is merged away already, or it is the same one.
    }
  }

  Future<void> _ownerAnswers() async {
    await _ownerMerges();
    final review = ReviewList(sim.hub.db);
    for (final line in await review.items()) {
      if (line.action != AuditAction.syncSameDelivery.db &&
          line.action != AuditAction.syncSameSupplier.db) {
        continue;
      }
      if (random.nextBool()) {
        final answer = await review.restore(line, approvedBy: 'Owner');
        say('the owner: ${line.action} — one ($answer)');
        done['one'] = (done['one'] ?? 0) + 1;
      } else {
        await review.keep(line, approvedBy: 'Owner');
        say('the owner: ${line.action} — two');
      }
    }
  }
}

/// EVERY PURCHASE, PURCHASE RETURN AND ENTRY OF A SUPPLIER'S ACCOUNT ANY
/// DEVICE EVER WROTE — kept outside the databases, like the money of the
/// customers (`ShopBooks`).
class SupplierBook {
  static const Map<String, String> _scan = {
    'purchases': 'SELECT h.uuid, s.uuid AS supplier, h.purchase_no, '
        'h.total_minor, h.total_base_minor, h.paid_minor, h.currency_code, '
        'h.purchased_at FROM purchases h '
        'JOIN suppliers s ON s.id = h.supplier_id',
    // (Orders, app 2.0.6: no money and no goods, but none may vanish.)
    'purchase_orders': 'SELECT o.uuid, s.uuid AS supplier, o.order_no, '
        'o.ordered_at, o.currency_code, o.note FROM purchase_orders o '
        'JOIN suppliers s ON s.id = o.supplier_id',
    'purchase_returns': 'SELECT r.uuid, s.uuid AS supplier, r.return_no, '
        'r.total_minor, r.cash_minor, r.currency_code FROM purchase_returns r '
        'JOIN suppliers s ON s.id = r.supplier_id',
    'supplier_transactions': 'SELECT t.uuid, s.uuid AS supplier, t.type, '
        't.direction, t.amount_minor, t.currency_code, t.paid_minor, '
        't.from_drawer, t.receipt_no, t.dated_at FROM supplier_transactions t '
        'JOIN suppliers s ON s.id = t.supplier_id',
  };

  final Map<String, Map<String, (SimDevice, Map<String, Object?>)>> _made = {
    for (final table in _scan.keys) table: {},
  };

  int count(String table) => _made[table]!.length;

  static Future<Map<String, Map<String, Object?>>> _held(
    Database db,
    String table,
  ) async =>
      {
        for (final row in await db.rawQuery(_scan[table]!))
          SyncSchema.uuidText(row['uuid']): {
            for (final MapEntry(:key, :value) in row.entries)
              if (key != 'uuid')
                key: value is List<int> ? SyncSchema.uuidText(value) : value,
          },
      };

  Future<void> note(SimDevice device) async {
    for (final table in _scan.keys) {
      for (final MapEntry(:key, :value)
          in (await _held(device.db, table)).entries) {
        _made[table]!.putIfAbsent(key, () => (device, value));
      }
    }
  }

  /// WHAT NOBODY WROTE BUT THE SYNC: a purchase voided or corrected
  /// "anyway", whose rest arrived afterwards, takes that rest back at once
  /// (`PurchaseRepository.finishForcedVoids`) — the exact opposite of an
  /// entry of such a purchase, or of one it corrected. Only those: any
  /// other entry the book does not know still breaks the law. (Seed 30076:
  /// it came with a hand-in, and nobody worked before the laws were asked.)
  Future<List<Map<String, Object?>>> _takenBackBySync(Database db) async {
    final purchases = {
      for (final row in await db.query('purchases')) row['id']! as int: row,
    };
    final forced = <int>{};
    for (final row in await db.query(
      'audit_log',
      where: "entity_type = 'purchase' AND action IN (?, ?)",
      whereArgs: [
        AuditAction.purchaseVoidAnyway.db,
        AuditAction.purchaseCorrectAnyway.db,
      ],
    )) {
      var id = row['entity_id'] as int?;
      while (id != null && forced.add(id)) {
        id = purchases[id]?['corrects_id'] as int?;
      }
    }
    final entries = {
      for (final row in await db.query('supplier_transactions'))
        row['id']! as int: row,
    };
    final held = await _held(db, 'supplier_transactions');
    return [
      for (final row in entries.values)
        if (entries[row['reverses_id']] case final entry?
            when row['type'] == 'REVERSAL' &&
                !_made['supplier_transactions']!
                    .containsKey(SyncSchema.uuidText(row['uuid'])) &&
                forced.contains(entry['purchase_id']) &&
                purchases[entry['purchase_id']]?['voided_at'] != null &&
                row['supplier_id'] == entry['supplier_id'] &&
                row['currency_code'] == entry['currency_code'] &&
                row['amount_minor'] == entry['amount_minor'] &&
                row['direction'] == -(entry['direction']! as int))
          held[SyncSchema.uuidText(row['uuid'])]!,
    ];
  }

  /// Everything in the book is on the main device as it was written, and
  /// what is owed there is what the book adds up to. [excused]: devices that
  /// are away with what they made.
  Future<void> expectOnMain(
    SimDevice main, {
    Set<SimDevice> excused = const {},
    String when = '',
  }) async {
    var whole = true;
    final one = await SimPurchases.oneOf(main.db);
    Map<String, Object?> asOne(Map<String, Object?> facts) =>
        {...facts, 'supplier': one('${facts['supplier']}')};
    for (final table in _scan.keys) {
      final here = await _held(main.db, table);
      // (An entry stays on the account it was written on, merged or not.)
      final moves = table != 'supplier_transactions';
      final elsewhere = <String>{
        for (final device in excused) ...(await _held(device.db, table)).keys,
      };
      final missing = <String>[];
      for (final MapEntry(key: uuid, value: (maker, facts))
          in _made[table]!.entries) {
        final row = here[uuid];
        if (row == null) {
          whole = false;
          if (!excused.contains(maker) && !elsewhere.contains(uuid)) {
            missing.add('$uuid of ${maker.name}: $facts');
          }
          continue;
        }
        expect(moves ? asOne(row) : row, moves ? asOne(facts) : facts,
            reason: '$when — $table $uuid of ${maker.name} is what it was');
      }
      expect(missing, isEmpty,
          reason: '$when — MONEY VANISHED: $table made on a device and not '
              'on the main device');
    }
    if (!whole) return;
    final sums = <String, int>{};
    for (final facts in [
      for (final (_, facts) in _made['supplier_transactions']!.values) facts,
      ...await _takenBackBySync(main.db),
    ]) {
      final key = '${one('${facts['supplier']}')} ${facts['currency_code']}';
      sums[key] = (sums[key] ?? 0) +
          (facts['direction']! as int) * (facts['amount_minor']! as int);
    }
    sums.removeWhere((_, owed) => owed == 0);
    final there = <String, int>{};
    for (final MapEntry(:key, :value)
        in (await SimPurchases.balances(main.db)).entries) {
      final [supplier, code] = key.split(' ');
      there['${one(supplier)} $code'] =
          (there['${one(supplier)} $code'] ?? 0) + value;
    }
    there.removeWhere((_, owed) => owed == 0);
    expect(there, sums,
        reason: '$when — what is owed to every supplier is what was '
            'recorded, on whatever device; entries nobody wrote down: ${{
          for (final MapEntry(:key, :value)
              in (await _held(main.db, 'supplier_transactions')).entries)
            if (!_made['supplier_transactions']!.containsKey(key)) key: value,
        }}');
  }
}
