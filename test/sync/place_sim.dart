import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stocktake.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// SEVERAL PLACES IN THE SIMULATOR (app 2.0.2, docs/inventory-design.md §3,
/// §6.4, §10): what a shop's devices do with warehouses, vans, transfers and
/// stocktakes — through the app's own repositories — and THE LAW OF
/// TRANSFERS (goods law 4) and of stocktakes.
class PlaceOps {
  PlaceOps(this.db, this.random, this.tag, {this.client = false});

  final Database db;
  final Random random;
  final String Function() tag;
  final bool client;

  late final List<(String, int, Future<void> Function())> steps = [
    ('transfer sent', 4, send),
    ('transfer received', 6, receive),
    ('transfer followed up', 3, followUp),
    ('stocktake counted', 4, countLine),
    ('stocktake line replaced', 1, replaceLine),
    if (!client) ...[
      ('places', 4, places),
      ('device place', 1, devicePlace),
      ('stocktake opened', 2, openStocktake),
      ('stocktake applied', 2, applyStocktake),
    ] else
      // A counter opens one too (app 2.0.5).
      ('stocktake opened', 1, openStocktake),
  ];

  /// Its own dice, so that the steps of the older seeds stay what they were.
  final Random _again = Random(816);

  T? _one<T>(List<T> of) => of.isEmpty ? null : of[random.nextInt(of.length)];

  Future<int?> _pick(String table, {String? where}) async =>
      _one(
            await db.query(table, columns: ['id'], where: where, orderBy: 'id'),
          )?['id']
          as int?;

  /// [run], unless the app's own rules say no.
  static Future<void> allowed(Future<void> Function() run) async {
    try {
      await run();
    } on TransferException {
      // Said already, more than is on the way, nothing to send…
    } on StocktakeException {
      // Finished here already, or nothing counted.
    } on LocationException {
      // A name taken, a place in use.
    } on HubOnlyException {
      // Only the main device, or counters may not move stock.
    } on StateError {
      // Stock is switched off.
    }
  }

  /// The one place a distributor's phone knows the stock of (app 2.0.7): it
  /// sends from there and counts there, as its screens let it. Null on every
  /// other device: any place.
  Future<int?> _only() async => client && await FieldPhone.isOne(db)
      ? await (await StockLedger.open(db))?.sellsFrom()
      : null;

  Future<bool> get _on async =>
      await StockLedger.switchedOnAt(db) != null &&
      await LocationRepository.isOn(db);

  /// The places goods can be at (never "on the way").
  Future<List<int>> _places() async => [
    for (final row in await db.query(
      'stock_locations',
      columns: ['id'],
      where: "is_active = 1 AND kind != 'TRANSIT'",
      orderBy: 'id',
    ))
      row['id']! as int,
  ];

  // ---- The main device ---------------------------------------------------------

  /// Switches several places on (or, now and then, off), adds a warehouse
  /// or a van, flips "receive with confirmation", switches one off or on.
  Future<void> places() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final places = LocationRepository(db);
    if (!await LocationRepository.isOn(db)) {
      await places.switchOn();
    }
    // A shop that switched several places on soon has two of them: the
    // transfers and stocktakes below need somewhere to go.
    if ((await _places()).length < 3) {
      await places.add(
        name: 'Place ${tag()}',
        kind: random.nextBool() ? StockLocation.van : StockLocation.warehouse,
        needsReceipt: random.nextInt(3) == 0 ? null : random.nextBool(),
      );
      return;
    }
    switch (random.nextInt(20)) {
      case 0:
        await places.switchOff();
      case 1 || 2 || 3:
        await places.add(
          name: 'Place ${tag()}',
          kind: random.nextBool() ? StockLocation.van : StockLocation.warehouse,
          needsReceipt: random.nextInt(3) == 0 ? null : random.nextBool(),
        );
      case 4 || 5:
        final id = await _pick(
          'stock_locations',
          where: "kind IN ('WAREHOUSE', 'VAN')",
        );
        if (id != null) await places.setNeedsReceipt(id, random.nextBool());
      case 6:
        final id = await _pick(
          'stock_locations',
          where: "kind IN ('WAREHOUSE', 'VAN')",
        );
        if (id != null) await places.setActive(id, random.nextInt(3) > 0);
      default:
        final id = await _pick(
          'stock_locations',
          where: "kind IN ('WAREHOUSE', 'VAN')",
        );
        if (id != null) await places.rename(id, 'Place ${tag()}');
    }
  });

  /// A device is given a place to sell from (or the shop again).
  Future<void> devicePlace() => allowed(() async {
    if (!await _on) return;
    final device = _one(
      await db.query(
        'devices',
        columns: ['device_no'],
        where: 'revoked_at IS NULL',
      ),
    );
    if (device == null) return;
    final place = random.nextInt(3) == 0 ? null : _one(await _places());
    await LocationRepository(db)
        .setDeviceLocation(device['device_no']! as int, place);
  });

  Future<void> openStocktake() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final place = await _only() ?? _one(await _places());
    if (place == null) return;
    final takes = StocktakeRepository(db);
    final scope = random.nextInt(3) == 0
        ? StocktakeScope.list
        : StocktakeScope.all;
    await takes.open(
      name: 'Stocktake ${tag()}',
      locationId: place,
      scope: scope,
      part: scope == StocktakeScope.list
          ? await takes.uuidsOf('products', [
              for (var i = 0; i < 3; i++)
                ?await _pick(
                  'products',
                  where: StockLedger.trackedSql('products'),
                ),
            ])
          : const [],
      hideExpected: random.nextBool(),
    );
  });

  Future<void> applyStocktake() => allowed(() async {
    final id = await _pick('stocktakes', where: "status = 'OPEN'");
    if (id == null) return;
    final takes = StocktakeRepository(db);
    if (random.nextInt(5) == 0) {
      await takes.cancel(id);
      return;
    }
    var review = await takes.review(id);
    // "Count again" (app 2.0.5): in place of whatever was counted.
    if (review.differences.isNotEmpty && _again.nextInt(3) == 0) {
      final item = review.differences[_again.nextInt(review.differences.length)];
      await takes.recount(
        id,
        productId: item.productId,
        countedThousandths: 1000 * _again.nextInt(30),
      );
      review = await takes.review(id);
    }
    await takes.apply(
      id,
      choices: StocktakeChoices(
        keepDevice: {
          for (final item in review.twice)
            if (random.nextBool()) item.productId: item.byDevice.keys.first,
        },
        countedBefore: {
          for (final item in review.soldMeanwhile)
            if (random.nextBool()) item.productId,
        },
        missingToZero: random.nextInt(4) == 0,
      ),
    );
  });

  // ---- Everybody ----------------------------------------------------------------

  Future<void> send() => allowed(() async {
    if (!await _on) return;
    final places = await _places();
    if (places.length < 2) return;
    final from = await _only() ?? _one(places)!;
    final to = _one([
      for (final id in places)
        if (id != from) id,
    ])!;
    final products = await db.query(
      'products',
      columns: ['id', 'name'],
      where: StockLedger.trackedSql('products'),
      orderBy: 'id',
    );
    if (products.isEmpty) return;
    final lines = <int, TransferDraftLine>{};
    for (var i = 1 + random.nextInt(3); i > 0; i--) {
      final product = _one(products)!;
      final qty = 1000 * (1 + random.nextInt(12));
      lines[product['id']! as int] = TransferDraftLine(
        productId: product['id']! as int,
        productName: product['name']! as String,
        qtyThousandths: qty,
        baseQtyThousandths: qty,
      );
    }
    await TransferRepository(db)
        .send(fromId: from, toId: to, lines: lines.values.toList());
  });

  static const _unanswered =
      'needs_receipt = 1 AND NOT EXISTS (SELECT 1 '
      'FROM transfer_receipts r WHERE r.transfer_id = stock_transfers.id)';
  static const _received =
      'needs_receipt = 1 AND EXISTS (SELECT 1 '
      "FROM transfer_receipts r WHERE r.transfer_id = stock_transfers.id "
      "AND r.kind = 'RECEIVED')";

  /// The first word about a transfer: received (all, short or more), or
  /// cancelled.
  Future<void> receive() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    // Mostly one nobody said anything about yet; now and then any (the
    // app says no to a second first word).
    final id = await _pick(
      'stock_transfers',
      where: random.nextInt(4) == 0 ? 'needs_receipt = 1' : _unanswered,
    );
    if (id == null) return;
    final transfers = TransferRepository(db);
    final transfer = await transfers.transfer(id);
    if (transfer == null) return;
    if (random.nextInt(5) == 0) {
      await transfers.cancel(id);
      return;
    }
    await transfers.receive(id, {
      for (final line in transfer.lines)
        line.id: switch (random.nextInt(5)) {
          0 => line.baseQtyThousandths ~/ 2,
          1 => line.baseQtyThousandths + 1000,
          _ => line.baseQtyThousandths,
        },
    });
  });

  /// What was still on the way: came later, never left, or is lost.
  Future<void> followUp() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final id = await _pick(
      'stock_transfers',
      where: random.nextInt(4) == 0 ? 'needs_receipt = 1' : _received,
    );
    if (id == null) return;
    final transfers = TransferRepository(db);
    final transfer = await transfers.transfer(id);
    if (transfer == null || transfer.onTheWayThousandths <= 0) return;
    const kinds = [ReceiptKind.later, ReceiptKind.returned, ReceiptKind.lost];
    await transfers.resolve(id, kinds[random.nextInt(kinds.length)], {
      for (final line in transfer.lines)
        if (line.onTheWayThousandths > 0)
          line.id: random.nextBool()
              ? line.onTheWayThousandths
              : (line.onTheWayThousandths ~/ 2000) * 1000,
    });
  });

  Future<void> countLine() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final take = await _pick('stocktakes', where: "status = 'OPEN'");
    final product = await _pick(
      'products',
      where: StockLedger.trackedSql('products'),
    );
    if (take == null || product == null) return;
    await StocktakeRepository(db).count(
      take,
      productId: product,
      countedThousandths: 1000 * random.nextInt(30),
      place: random.nextBool() ? 'shelf ${random.nextInt(3)}' : null,
    );
  });

  Future<void> replaceLine() => allowed(() async {
    if (await StockLedger.switchedOnAt(db) == null) return;
    final line = _one(
      await db.rawQuery(
        'SELECT l.id, l.stocktake_id, l.product_id FROM stocktake_lines l '
        "JOIN stocktakes s ON s.id = l.stocktake_id WHERE s.status = 'OPEN' "
        'AND l.product_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM '
        'stocktake_lines r WHERE r.replaces_id = l.id) ORDER BY l.id',
      ),
    );
    if (line == null) return;
    await StocktakeRepository(db).count(
      line['stocktake_id']! as int,
      productId: line['product_id']! as int,
      countedThousandths: 1000 * random.nextInt(30),
      replacesId: line['id']! as int,
    );
  });
}

abstract final class SimPlaces {
  /// THE LAW OF TRANSFERS (goods law 4) and of stocktakes, on the main
  /// device at rest:
  ///
  ///  4. of every line of every transfer, SENT = RECEIVED + ON THE WAY +
  ///     LOST + RETURNED (more received than sent is taken off the sender:
  ///     it is part of "returned" with the other sign). Nothing appears or
  ///     vanishes but what is written off as lost; on the way is never below
  ///     zero, and nothing is on the way of a transfer that needs no receipt
  ///     or was cancelled. Every transfer left its sender exactly once.
  ///     Of the first words about a transfer (received, cancelled) at most
  ///     one stands.
  ///  7. an applied stocktake counted each product once, with the
  ///     stocktake's mark. (That lines counted after it was finished reach
  ///     the review list is test/data/places_test.dart's: a clock that ran
  ///     ahead makes "after" a matter of the clock in the simulator.)
  static Future<void> expectPlaceLaw(
    SimDevice main,
    Iterable<SimDevice> others, {
    String when = '',
  }) async {
    final db = main.db;
    final transit =
        (await db.rawQuery('SELECT ${StockLedger.transitLocationSql} AS id'))
                .single['id']
            as int?;
    final lines = await db.rawQuery(
      'SELECT t.id, t.base_qty_thousandths AS sent, h.id AS transfer, '
      'h.transfer_no, h.from_location_id AS src, h.to_location_id AS dst, '
      'h.needs_receipt FROM stock_transfer_items t '
      'JOIN stock_transfers h ON h.id = t.transfer_id ORDER BY t.id',
    );
    for (final line in lines) {
      final moves = await db.rawQuery(
        'SELECT m.*, (SELECT b.type FROM stock_movements b '
        'WHERE b.id = m.reverses_id) AS reversed_type FROM stock_movements m '
        'WHERE m.transfer_item_id = ?1 OR m.receipt_item_id IN '
        '(SELECT ri.id FROM transfer_receipt_items ri '
        'WHERE ri.transfer_item_id = ?1)',
        [line['id']],
      );
      var atSrc = 0, atDst = 0, way = 0, lost = 0, outs = 0;
      for (final move in moves) {
        final qty = move['qty_thousandths']! as int;
        final place = move['location_id'];
        final written =
            move['type'] == StockMovementType.writeOff.db ||
            move['reversed_type'] == StockMovementType.writeOff.db;
        if (written) lost -= qty;
        // The send itself (a paper about the transfer moves goods out of
        // "on the way", or — more came than was sent — out of the sender:
        // those hang on the paper's line, not on the transfer's).
        if (move['type'] == StockMovementType.transferOut.db &&
            move['transfer_item_id'] == line['id']) {
          outs++;
        }
        if (place == line['src']) atSrc += qty;
        if (place == line['dst']) atDst += qty;
        if (place == transit) way += qty;
      }
      final sent = line['sent']! as int;
      final returned = atSrc + sent;
      final what =
          '$when — ${main.name}: transfer ${line['transfer_no']}, '
          'line ${line['id']}';
      expect(
        outs,
        1,
        reason:
            '$what left its sender once: ${[for (final m in moves) '${m['type']}@${m['location_id']} ${m['qty_thousandths']} '
                  'line ${m['transfer_item_id']} paper ${m['receipt_item_id']} '
                  'dev ${m['device_id']} at ${m['moved_at']}'].join('; ')}',
      );
      expect(
        sent,
        atDst + way + lost + returned,
        reason:
            '$what: sent $sent = received $atDst + on the way $way + '
            'lost $lost + returned $returned',
      );
      expect(
        way,
        greaterThanOrEqualTo(0),
        reason: '$what: on the way is never below zero',
      );
      if (line['needs_receipt'] == 0) {
        expect(way, 0, reason: '$what: one step, nothing on the way');
      }
    }
    // Every paper about a transfer moved its goods (one that moved nothing
    // would leave the sum above true: the goods would stay on the way).
    for (final item in await db.rawQuery(
      'SELECT ri.id, r.receipt_no, r.kind FROM transfer_receipt_items ri '
      'JOIN transfer_receipts r ON r.id = ri.receipt_id '
      'JOIN products p ON p.id = ri.product_id '
      'WHERE ri.base_qty_thousandths > 0 AND ${StockLedger.trackedSql('p')} '
      'AND EXISTS (SELECT 1 FROM stock_movements s '
      'WHERE s.transfer_item_id = ri.transfer_item_id) '
      'AND NOT EXISTS (SELECT 1 FROM stock_movements m '
      'WHERE m.receipt_item_id = ri.id)',
    )) {
      fail(
        '$when — ${main.name}: paper ${item['receipt_no']} '
        '(${item['kind']}) about a transfer moved no goods',
      );
    }
    for (final transfer in await db.query('stock_transfers')) {
      final read = await TransferRepository(db)
          .transfer(transfer['id']! as int);
      final standing = [
        for (final receipt in read!.receipts)
          if (receipt.kind.opens && !receipt.undone) receipt,
      ];
      final what = '$when — ${main.name}: transfer ${transfer['transfer_no']}';
      expect(
        standing.length,
        lessThanOrEqualTo(1),
        reason: '$what: one first word stands',
      );
      if (standing.isNotEmpty &&
          standing.single.kind == ReceiptKind.cancelled) {
        expect(
          read.onTheWayThousandths,
          0,
          reason: '$what was cancelled: nothing on the way',
        );
      }
    }
    // What a transfer is, every device agrees on.
    for (final device in others) {
      for (final transfer in await device.db.query('stock_transfers')) {
        final uuid = transfer['uuid'];
        final there = await TransferRepository(device.db)
            .transfer(transfer['id']! as int);
        final here = await db.query(
          'stock_transfers',
          columns: ['id'],
          where: 'uuid = ?',
          whereArgs: [uuid],
        );
        if (here.isEmpty) continue;
        final mine = await TransferRepository(db)
            .transfer(here.single['id']! as int);
        expect(
          there!.status,
          mine!.status,
          reason:
              '$when — ${device.name}: transfer '
              '${SyncSchema.uuidText(uuid)} stands as on ${main.name}',
        );
      }
    }

    // 7.
    for (final take in await db.query(
      'stocktakes',
      where: "status = 'APPLIED'",
    )) {
      final counts = await db.rawQuery(
        'SELECT product_id, COUNT(*) AS n FROM stock_movements '
        "WHERE stocktake_id = ? AND type IN ('COUNT', 'OPENING') "
        'GROUP BY product_id, device_id HAVING COUNT(*) > 1',
        [take['id']],
      );
      // (By one main device: one that takes over without having heard that
      // the last one had finished the stocktake finishes it too. Both are
      // counts with their dates, the later one says how many there are.)
      expect(
        counts,
        isEmpty,
        reason:
            '$when — ${main.name}: stocktake ${take['name']} counted '
            'each product once',
      );
    }
  }
}
