import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/stats_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/product_revival.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sim_cards.dart';
import 'simulator.dart';

/// A DELETED PRODUCT MADE AGAIN (app 1.4.3, `ProductRevival`), against the
/// simulator — real database files, the app's own sessions, the app's own
/// sale, the app's own product form (`ProductRepository`).
///
/// The owner: "Restoring a deleted product by re-creating it (same barcode)
/// links back cleanly, no duplicates."
///
/// The story every test tells a part of: the main device deletes a product
/// nothing was sold of ("Tea", barcode 6281000000017) while Counter 2 is
/// apart; Counter 2 — which cannot know — sells it. The laws at rest, in
/// every case: ONE product carries the barcode on every device, EVERY SOLD
/// LINE IS LINKED TO IT, every device holds the same rows (`settleShop`),
/// and the statistics read the same on every device.
///
/// (Goods have no stock quantities in Souqi — only card codes are counted,
/// and a product with card codes can never be hard-deleted — so "the stock
/// of the product made again" is not a figure that could go wrong.)
void main() {
  setUpAll(sqfliteFfiInit);

  const barcode = '6281000000017';

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;
  late String tea;

  final ctx = CurrencyContext.of(
    [
      Currency(
        code: 'SYP',
        nameAr: 'SYP',
        nameEn: 'SYP',
        decimalPlaces: 0,
        rate: RateFraction.one,
        rateUpdatedAt: DateTime.utc(2026),
      ),
    ],
    baseCode: 'SYP',
  );

  Database hub() => sim.hub.db;
  ReviewList list() => ReviewList(hub());

  Future<void> everybody([List<SimDevice>? devices, bool cuts = false]) =>
      settleShop(sim, devices ?? [c2, c3], cuts: cuts);

  Future<String> uuidOf(SimDevice device, String table, int id) async =>
      SyncSchema.uuidText(
        (await device.db
                .query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
            .single['uuid'],
      );

  Future<Map<String, Object?>?> row(
    SimDevice device,
    String table,
    String uuid,
  ) async {
    final rows = await device.db.query(
      table,
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(uuid)],
    );
    return rows.isEmpty ? null : rows.single;
  }

  /// A product made on [device] through the app's own product form.
  Future<String> make(
    SimDevice device,
    String name, {
    String? barcode,
    String? code,
    int price = 1500,
    bool active = true,
  }) async {
    final id = await ProductRepository(device.db).insert(
      Product(
        name: name,
        barcode: barcode,
        code: code,
        kind: ProductKind.goods,
        priceMinor: price,
        currencyCode: 'SYP',
        isActive: active,
      ),
    );
    return uuidOf(device, 'products', id);
  }

  /// The app's own "delete" of a product: gone, when nothing was sold of
  /// it here.
  Future<void> delete(SimDevice device, String uuid) async {
    final id = (await row(device, 'products', uuid))!['id']! as int;
    expect(
      await ProductRepository(device.db).delete(id),
      ProductDeleteResult.deleted,
    );
  }

  /// The app's own sale of [qty] of the product on [device], asking nobody.
  /// The line's uuid.
  Future<String> sell(SimDevice device, String product, {int qty = 1}) async {
    final p = (await row(device, 'products', product))!;
    final saved = await InvoiceRepository(device.db, codeCipher: device.cipher)
        .save(
      Invoice.fromCart(
        cart: const Cart().add(
          CartLine(
            productId: p['id']! as int,
            name: p['name']! as String,
            kind: ProductKind.goods,
            unitPriceMinor: p['price_minor']! as int,
            priceCurrencyCode: 'SYP',
            qtyThousandths: qty * 1000,
          ),
        ),
        ctx: ctx,
        createdAt: DateTime.now().add(device.clockSkew).toUtc(),
      ),
    );
    final line = (await device.db.query(
      'invoice_items',
      columns: ['id'],
      where: 'invoice_id = ?',
      whereArgs: [saved.id],
    ))
        .single;
    return uuidOf(device, 'invoice_items', line['id']! as int);
  }

  /// The product (uuid) the line is linked to on [device]; null = none.
  Future<String?> linkOf(SimDevice device, String line) async {
    final rows = await device.db.rawQuery(
      'SELECT p.uuid FROM invoice_items i '
      'LEFT JOIN products p ON p.id = i.product_id WHERE i.uuid = ?',
      [SyncSchema.uuidFromText(line)],
    );
    expect(rows, hasLength(1), reason: '${device.name} holds the line');
    final uuid = rows.single['uuid'];
    return uuid == null ? null : SyncSchema.uuidText(uuid);
  }

  Future<List<String>> carrying(SimDevice device, String barcode) async => [
        for (final p in await device.db
            .query('products', where: 'barcode = ?', whereArgs: [barcode]))
          SyncSchema.uuidText(p['uuid']),
      ];

  /// The "top products" table of the statistics, as a person reads it.
  Future<List<String>> statistics(SimDevice device) async => [
        for (final stat in await StatsRepository(device.db).topProducts(
          from: DateTime.utc(2000),
          to: DateTime.utc(2100),
          baseDecimals: 0,
          ranking: ProductRanking.sales,
        ))
          '${stat.name}: ${stat.salesCount} sales, ${stat.qtyThousandths} / '
              '${stat.amountBaseMinor}'
              '${stat.productId == null ? ' (no product)' : ''}',
      ];

  Future<List<Map<String, Object?>>> audit(AuditAction action) async => [
        for (final line in await hub().query(
          'audit_log',
          where: 'action = ?',
          whereArgs: [action.db],
          orderBy: 'id',
        ))
          {
            ...(jsonDecode(line['details']! as String) as Map)
                .cast<String, Object?>(),
            'product_id': line['product_id'],
            'product_name': line['product_name'],
          },
      ];

  /// THE LAWS AT REST: one product [product] carries the barcode on every
  /// device, every one of [lines] is linked to it, the statistics read the
  /// same everywhere — and count every line under ONE product.
  Future<void> expectOneProduct(
    String product,
    List<String> lines, {
    List<SimDevice>? devices,
  }) async {
    final all = [sim.hub, ...devices ?? [c2, c3]];
    final shop = await statistics(sim.hub);
    expect(shop, hasLength(1), reason: 'one row in the statistics: $shop');
    expect(shop.single, contains('${lines.length} sales'));
    expect(shop.single, isNot(contains('no product')));
    for (final device in all) {
      expect(
        await carrying(device, barcode),
        [product],
        reason: '${device.name}: one product with the barcode',
      );
      for (final line in lines) {
        expect(
          await linkOf(device, line),
          product,
          reason: '${device.name}: the line is linked to the product',
        );
      }
      expect(await statistics(device), shop, reason: device.name);
    }
  }

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
    tea = await make(sim.hub, 'Tea', barcode: barcode, code: 'T1');
    await everybody();
  });
  tearDown(() => sim.close());

  group('deleted on the main device, sold on a counter meanwhile', () {
    test('and never made again: the sale stands without the product, the '
        'owner sees it — and the line on the list knows what the product '
        'was', () async {
      await delete(sim.hub, tea);
      // The main device remembers what it deleted, for as long as a device
      // that has not heard may still sell it.
      final memory = await SyncStore(hub()).readPrefix(ProductRevival.prefix);
      expect(memory.keys.single, '${ProductRevival.prefix}$tea');
      final was = jsonDecode(memory.values.single! as String) as Map;
      expect(was['barcode'], barcode);
      expect(was['code'], 'T1');
      expect(was['name'], 'Tea');
      expect(was['name_norm'], 'tea');
      expect(was['row'], containsPair('price_minor', 1500));
      expect(was.containsKey('lines'), isFalse);

      final first = await sell(c2, tea);
      final second = await sell(c2, tea, qty: 3);
      await everybody();
      for (final device in [sim.hub, c2, c3]) {
        expect(await device.db.query('products'), isEmpty);
        expect(await linkOf(device, first), isNull);
        expect(await linkOf(device, second), isNull);
        expect(await statistics(device), await statistics(sim.hub));
      }
      // One line of the list per line sold.
      final items = await list().items();
      expect(items, hasLength(2));
      for (final item in items) {
        expect(item.action, AuditAction.syncSoldDeleted.db);
        expect(item.details['device'], (await c2.identity()).deviceNo);
        expect(item.details['names'], 'Tea');
        expect(item.details['product'], tea);
        expect(item.details['barcode'], barcode);
        expect(ReviewList.canRestore(item), isTrue);
      }
      expect({for (final item in items) item.details['row']}, {first, second});
      expect(await audit(AuditAction.productRelinked), isEmpty);
      // …and the main device remembers which lines wait for the product.
      final waits = jsonDecode(
        (await SyncStore(hub()).readPrefix(ProductRevival.prefix)).values.single!
            as String,
      ) as Map;
      expect((waits['lines'] as List).toSet(), {first, second});
    });

    test('made again on the main device BEFORE the counter syncs: the line '
        'links by itself — nothing for the owner to answer', () async {
      await delete(sim.hub, tea);
      final first = await sell(c2, tea);
      final second = await sell(c2, tea, qty: 3);
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      expect(again, isNot(tea));
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [first, second]);
      final lines = await audit(AuditAction.productRelinked);
      expect(lines, isNotEmpty);
      expect(lines.first['product_name'], 'Tea');
      expect(lines.first['device'], (await c2.identity()).deviceNo);
      expect(await audit(AuditAction.syncSoldDeleted), isEmpty);
      // And what it sells from here on is the new product's, like any sale.
      final third = await sell(c2, again);
      await everybody();
      await expectOneProduct(again, [first, second, third]);
    });

    test('the same through connections cut anywhere', () async {
      await delete(sim.hub, tea);
      final lines = [await sell(c2, tea), await sell(c2, tea, qty: 2)];
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      for (var i = 0; i < 4; i++) {
        await sim.sync(c2, cutAfter: 1 + i);
        await sim.sync(c3, cutClientAfter: 1 + i);
        await sim.sync(c2, cutClientAfter: 2 + i);
      }
      await everybody(null, true);
      expect(await list().count(), 0);
      await expectOneProduct(again, lines);
    });

    test('made again on the main device AFTER the counter synced: the lines '
        'on the list are linked and leave it by themselves', () async {
      await delete(sim.hub, tea);
      final first = await sell(c2, tea);
      final second = await sell(c2, tea, qty: 3);
      await everybody();
      expect(await list().count(), 2);

      final again = await make(sim.hub, 'Tea — green', barcode: barcode);
      // The product form saved: nothing more to do.
      expect(await list().count(), 0);
      final said = (await audit(AuditAction.productRelinked)).single;
      expect(said['product_name'], 'Tea — green');
      expect(said['lines'], 2);
      expect(said['was_name'], 'Tea');
      await everybody();
      await expectOneProduct(again, [first, second]);
    });

    test('made again on ANOTHER counter, while a third still sells the old '
        'one: everything ends on the one product', () async {
      await delete(sim.hub, tea);
      final early = await sell(c2, tea);
      await everybody([c2]);
      expect(await list().count(), 1);
      // Counter 3 has heard of the delete and makes the product again;
      // Counter 2 was told too — but a Counter 4 was not, and sells on.
      final c4 = await sim.join('Counter 4');
      await delete(sim.hub, await make(sim.hub, 'Soap', barcode: '6289'));
      await everybody([c3]);
      final again = await make(c3, 'Tea', barcode: barcode);
      final byMaker = await sell(c3, again);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      // The product arrived: the line that waited on the list is linked.
      expect(await list().count(), 0);
      await everybody([c2, c3, c4]);
      await expectOneProduct(again, [early, byMaker], devices: [c2, c3, c4]);
    });

    test('a counter that still sells the old product after it was made '
        'again: its lines link as they arrive', () async {
      await delete(sim.hub, tea);
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      await everybody([c3]);
      // Counter 2 has not been reached since before the delete.
      final late = [await sell(c2, tea), await sell(c2, tea)];
      final fresh = await sell(c3, again);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [...late, fresh]);
    });

    test('a counter that deleted the old product itself, late: the product '
        'made again is not touched', () async {
      await delete(c3, tea);
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [line]);
      expect((await row(sim.hub, 'products', again))!['is_active'], 1);
    });

    test('deleted by a COUNTER, sold on another, made again on the main '
        'device: the same', () async {
      // Counter 3 deletes; the main device carries it out (nothing was
      // sold of it there) and remembers what it was.
      await delete(c3, tea);
      await everybody([c3]);
      expect(await row(sim.hub, 'products', tea), isNull);
      expect(
        (await SyncStore(hub()).readPrefix(ProductRevival.prefix)).keys,
        ['${ProductRevival.prefix}$tea'],
      );
      final line = await sell(c2, tea);
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [line]);
    });

    test('another product of another barcode is nobody\'s stand-in',
        () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await make(sim.hub, 'Tea', barcode: '6281000000024');
      await everybody();
      expect(await linkOf(sim.hub, line), isNull);
      expect((await list().items()).single.action,
          AuditAction.syncSoldDeleted.db);
    });

    test('the memory of what was deleted goes when every device has heard '
        'of the delete', () async {
      await delete(sim.hub, tea);
      expect(await SyncStore(hub()).countPrefix(ProductRevival.prefix), 1);
      await everybody();
      await SyncRepository(hub()).compact();
      expect(await SyncStore(hub()).countPrefix(ProductRevival.prefix), 0);
    });
  });

  group('"Bring it back" on the line of the review list', () {
    test('no product has the barcode: the product is made again from what '
        'the line and the main device remember, every line sold of it is '
        'linked, and every one of them leaves the list', () async {
      await delete(sim.hub, tea);
      final first = await sell(c2, tea);
      final second = await sell(c2, tea, qty: 3);
      await everybody();
      final items = await list().items();
      expect(items, hasLength(2));

      expect(
        await list().restore(items.first, approvedBy: 'Owner'),
        ReviewRestore.done,
      );
      expect(await list().count(), 0, reason: 'both lines were answered');
      final back = (await hub().query('products')).single;
      expect(back['name'], 'Tea');
      expect(back['name_norm'], 'tea');
      expect(back['barcode'], barcode);
      expect(back['code'], 'T1');
      expect(back['kind'], 'GOODS');
      expect(back['price_minor'], 1500);
      expect(back['currency_code'], 'SYP');
      expect(back['is_active'], 1);
      final again = SyncSchema.uuidText(back['uuid']);
      expect(again, isNot(tea));

      final said = (await audit(AuditAction.productRelinked)).single;
      expect(said['lines'], 2);
      expect(said['made'], 1);
      expect(said['approved_by'], 'Owner');
      final decided = (await audit(AuditAction.reviewDecision)).single;
      expect(decided['about'], AuditAction.syncSoldDeleted.db);
      expect(decided['decision'], 'restore');

      await everybody();
      await expectOneProduct(again, [first, second]);
      // Tapped again on a stale screen: never a second product.
      expect(await list().restore(items.last), ReviewRestore.done);
      expect(await hub().query('products'), hasLength(1));
    });

    test('app 2.0.2: the product comes back IN ITS GROUP — the group it was '
        'in when it was deleted, when that group is still there', () async {
      final drinks = await hub().insert(
        'product_groups',
        {'name': 'Drinks', 'name_norm': 'drinks'},
      );
      final teaId = (await row(sim.hub, 'products', tea))!['id']! as int;
      await hub().update(
        'products',
        {'group_id': drinks},
        where: 'id = ?',
        whereArgs: [teaId],
      );
      await everybody();
      await delete(sim.hub, tea);
      final was = jsonDecode(
        (await SyncStore(hub()).readPrefix(ProductRevival.prefix))
            .values
            .single! as String,
      ) as Map;
      expect(was['group'], isNotNull, reason: 'the group is remembered');
      await sell(c2, tea);
      await everybody();
      final item = (await list().items()).single;
      expect(await list().restore(item), ReviewRestore.done);
      final back = (await hub().query('products')).single;
      expect(back['group_id'], drinks);
      await everybody();
      for (final device in [c2, c3]) {
        final there = (await device.db.rawQuery(
          'SELECT g.name FROM products p JOIN product_groups g '
          'ON g.id = p.group_id',
        ))
            .single;
        expect(there['name'], 'Drinks', reason: device.name);
      }
    });

    test('a product has the barcode (the list was not read since): that '
        'one, never a second', () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await everybody();
      final item = (await list().items()).single;
      // (Made behind the back of the app's product form: nothing swept.)
      final now = DateTime.now().millisecondsSinceEpoch;
      await hub().insert('products', {
        'name': 'Green tea',
        'name_norm': 'green tea',
        'barcode': barcode,
        'kind': 'GOODS',
        'price_minor': 900,
        'currency_code': 'SYP',
        'created_at': now,
        'updated_at': now,
      });
      final again =
          SyncSchema.uuidText((await hub().query('products')).single['uuid']);
      expect(await list().restore(item), ReviewRestore.done);
      expect(await hub().query('products'), hasLength(1));
      await everybody();
      await expectOneProduct(again, [line]);
    });

    test('a product of the same name without the barcode, switched off: it '
        'is that product — on sale again, and it takes the barcode',
        () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await everybody();
      final again = await make(sim.hub, 'TEA', active: false);
      expect(await list().count(), 1, reason: 'no barcode: nothing by itself');
      final item = (await list().items()).single;
      expect(await list().restore(item), ReviewRestore.done);
      final product = (await hub().query('products')).single;
      expect(product['is_active'], 1);
      expect(product['barcode'], barcode);
      expect(await list().count(), 0);
      await everybody();
      await expectOneProduct(again, [line]);
    });

    test('a counter that was away sells the old product after the owner '
        'brought it back: its line links as it arrives', () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await everybody([c2]);
      expect(
        await list().restore((await list().items()).single),
        ReviewRestore.done,
      );
      final again =
          SyncSchema.uuidText((await hub().query('products')).single['uuid']);
      // Counter 3 has not heard of anything.
      final late = await sell(c3, tea, qty: 2);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [line, late]);
    });

    test('"leave it" still only takes the line off the list', () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await everybody();
      await list().keep((await list().items()).single);
      expect(await list().count(), 0);
      expect(await hub().query('products'), isEmpty);
      expect(await linkOf(sim.hub, line), isNull);
      // Made again later: the line the owner left alone is linked all the
      // same — it is that product's sale.
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      await everybody();
      await expectOneProduct(again, [line]);
    });
  });

  group('two devices make the product again while apart', () {
    test('the same barcode, name, kind, unit and currency: they ARE one '
        'product — the second device\'s becomes the first\'s, with what it '
        'sold', () async {
      await delete(sim.hub, tea);
      await everybody();
      final onHub = await make(sim.hub, 'Tea', barcode: barcode);
      final onCounter = await make(c2, 'tea', barcode: barcode, price: 1500);
      expect(onCounter, isNot(onHub));
      final byHub = await sell(sim.hub, onHub);
      final byCounter = await sell(c2, onCounter, qty: 2);
      await everybody();
      expect(await row(sim.hub, 'products', onCounter), isNull);
      expect(await row(c2, 'products', onCounter), isNull);
      expect(await list().count(), 0, reason: 'nothing to decide');
      await expectOneProduct(onHub, [byHub, byCounter]);
      final said = (await audit(AuditAction.productRelinked)).single;
      expect(said['twin'], onCounter);
      expect(said['device'], (await c2.identity()).deviceNo);
      // The counter goes on selling it — and changing it — as its own.
      final more = await sell(c2, onHub);
      await ProductRepository(c2.db).setFavorite(
        (await row(c2, 'products', onHub))!['id']! as int,
        true,
      );
      await everybody();
      await expectOneProduct(onHub, [byHub, byCounter, more]);
      expect((await row(c3, 'products', onHub))!['is_favorite'], 1);
    });

    test('two counters, the main device has none: the first to arrive '
        'stays', () async {
      await delete(sim.hub, tea);
      await everybody();
      final first = await make(c2, 'Tea', barcode: barcode);
      final second = await make(c3, 'Tea', barcode: barcode);
      final a = await sell(c2, first);
      final b = await sell(c3, second);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(first, [a, b]);
    });

    test('through connections cut anywhere', () async {
      await delete(sim.hub, tea);
      await everybody();
      final onHub = await make(sim.hub, 'Tea', barcode: barcode);
      final onCounter = await make(c2, 'Tea', barcode: barcode);
      final lines = [await sell(c2, onCounter)];
      for (var i = 0; i < 5; i++) {
        await sim.sync(c2, cutAfter: 1 + i);
        lines.add(await sell(
          c2,
          await row(c2, 'products', onCounter) == null ? onHub : onCounter,
        ));
        await sim.sync(c2, cutClientAfter: 1 + i);
      }
      await everybody(null, true);
      expect(await list().count(), 0);
      await expectOneProduct(onHub, lines);
    });

    test('another NAME under the same barcode: two products, as before — '
        'the second goes without the barcode and the owner is asked',
        () async {
      await delete(sim.hub, tea);
      await everybody();
      final onHub = await make(sim.hub, 'Tea', barcode: barcode);
      final onCounter = await make(c2, 'Coffee', barcode: barcode);
      await everybody();
      for (final device in [sim.hub, c2, c3]) {
        expect(await carrying(device, barcode), [onHub]);
        expect((await row(device, 'products', onCounter))!['barcode'], isNull);
      }
      expect((await list().items()).single.action,
          AuditAction.syncDuplicate.db);
    });
  });

  group('a sale made between the upload and the news (a connection that '
      'stays open)', () {
    /// The news alone, as an open connection brings it a moment after the
    /// device's last upload: the main device's rows after the device's
    /// position, through the app's own applier — nothing goes up first.
    Future<void> newsOnly(SimDevice device) async {
      final batch = await SyncReader(hub()).read(
        after: await SyncStore(device.db).readInt(SyncStore.cursor),
        forDevice: (await device.identity()).deviceNo,
      );
      expect((await SyncApplier(device.db).apply(batch)).accepted, isTrue);
    }

    test('deleted on the main device: the counter keeps the product until '
        'its sale has gone up — the line arrives naming it, and the owner '
        'sees it', () async {
      await delete(sim.hub, tea);
      final line = await sell(c2, tea);
      await newsOnly(c2);
      expect(await row(c2, 'products', tea), isNotNull,
          reason: 'the delete waits for the sale');
      expect(await linkOf(c2, line), tea);
      await everybody();
      final item = (await list().items()).single;
      expect(item.action, AuditAction.syncSoldDeleted.db);
      expect(item.details['row'], line);
      expect(item.details['product'], tea);
      for (final device in [sim.hub, c2, c3]) {
        expect(await device.db.query('products'), isEmpty);
        expect(await linkOf(device, line), isNull);
      }
      // Brought back: linked on every device.
      expect(await list().restore(item), ReviewRestore.done);
      await everybody();
      final again =
          SyncSchema.uuidText((await hub().query('products')).single['uuid']);
      await expectOneProduct(again, [line]);
    });

    test('made again on the main device meanwhile: the line links to it',
        () async {
      await delete(sim.hub, tea);
      final again = await make(sim.hub, 'Tea', barcode: barcode);
      final line = await sell(c2, tea);
      await newsOnly(c2);
      expect(await linkOf(c2, line), tea);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(again, [line]);
    });

    test('two devices made it again: the counter\'s copy goes only after '
        'what it sold of it has gone up', () async {
      await delete(sim.hub, tea);
      await everybody();
      final onHub = await make(sim.hub, 'Tea', barcode: barcode);
      final onCounter = await make(c2, 'Tea', barcode: barcode);
      final first = await sell(c2, onCounter);
      // The upload is taken and answered; the news does not come yet.
      await sim.sync(c2, cutHubBefore: (m) => m.type == SyncMessageType.rows);
      expect(await row(sim.hub, 'products', onCounter), isNull);
      final later = await sell(c2, onCounter, qty: 2);
      await newsOnly(c2);
      expect(await row(c2, 'products', onCounter), isNotNull);
      expect(await linkOf(c2, later), onCounter);
      await everybody();
      expect(await list().count(), 0);
      await expectOneProduct(onHub, [first, later]);
    });
  });
}
