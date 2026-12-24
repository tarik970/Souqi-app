import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/product_merge_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/stocktake_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/stocktake.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'field_sim.dart';
import 'ops_14d.dart';
import 'purchase_sim.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// THE FIELD COPY (app 2.0.7, docs/inventory-design.md §16.3): what a
/// distributor's phone does not need it NEVER GETS — not when it is added,
/// not in the course of a day, not after a cut, a comparison, a hand-in, a
/// change of its van or of the main device, and not when somebody tries to
/// make it the main device. `FieldSim` reads every message.
void main() {
  setUpAll(sqfliteFfiInit);

  const teaCost = 1719191911;
  const paidPrice = 1823454321;
  const laterPrice = 1934567891;

  late Sim sim;
  late SimShop shop;
  late FieldSim field;
  late SimDevice counter;
  late String tea;
  late String sugar;
  late String supplier;
  late int vanA;
  late int vanB;

  Future<int> number(SimDevice device) async =>
      (await device.identity()).deviceNo;

  Future<int> placeOn(SimDevice device, int onHub) async => (await SimShop.idOf(
        device,
        'stock_locations',
        await SimShop.uuidOf(sim.hub.db, 'stock_locations', onHub),
      ))!;

  setUp(() async {
    sim = await Sim.open();
    shop = SimShop(sim);
    field = FieldSim(sim)
      ..secrets.addAll([
        '$teaCost',
        '$paidPrice',
        '$laterPrice',
        'Secretive Supplies',
        'NOTE-OF-THE-SHOP',
      ]);
    tea = await shop.product(sim.hub, 'Tea');
    sugar = await shop.product(sim.hub, 'Sugar');
    await sim.hub.db.rawUpdate(
      "UPDATE products SET cost_minor = $teaCost, cost_currency_code = 'SYP'",
    );
    await SimStock.switchOn(sim.hub);
    await SimPurchases.switchOn(sim.hub);
    final places = LocationRepository(sim.hub.db);
    await places.switchOn();
    vanA = await places.add(name: 'Van A', kind: StockLocation.van);
    vanB = await places.add(name: 'Van B', kind: StockLocation.van);
    supplier = await SimPurchases.supplier(sim.hub, 'Secretive Supplies');
    await SimPurchases.receive(sim.hub, supplier, {tea: 100, sugar: 50},
        price: paidPrice);
    counter = await sim.join('Counter');
  });
  tearDown(() => sim.close());

  /// A phone added as a distributor's, for [van].
  Future<SimDevice> distributor(String name, int van) async {
    field.phones.add(name);
    final phone = await sim.join(name, field: true);
    await LocationRepository(sim.hub.db)
        .setDeviceLocation(await number(phone), van);
    await sim.sync(phone);
    return phone;
  }

  /// [pieces] go from the shop to [van].
  Future<int> load(int van, Map<String, int> pieces) async =>
      TransferRepository(sim.hub.db).send(
        fromId: await SimStock.shop(sim.hub),
        toId: van,
        note: 'NOTE-OF-THE-SHOP'.substring(0, 4),
        lines: [
          for (final MapEntry(:key, :value) in pieces.entries)
            TransferDraftLine(
              productId: (await SimShop.idOf(sim.hub, 'products', key))!,
              productName: 'Product',
              qtyThousandths: value * 1000,
              baseQtyThousandths: value * 1000,
            ),
        ],
      );

  /// The phone says that everything on the way to it came.
  Future<void> receiveAll(SimDevice phone) async {
    final transfers = TransferRepository(phone.db);
    for (final row in await phone.db.rawQuery(
      'SELECT t.id FROM stock_transfers t WHERE NOT EXISTS '
      '(SELECT 1 FROM transfer_receipts r WHERE r.transfer_id = t.id)',
    )) {
      final id = row['id']! as int;
      final transfer = (await transfers.transfer(id))!;
      await transfers.receive(id, {
        for (final line in transfer.lines) line.id: line.baseQtyThousandths,
      });
    }
  }

  /// What the rest of the shop does meanwhile: none of it is the phone's.
  Future<void> dayInTheShop() async {
    await SimPurchases.receive(sim.hub, supplier, {tea: 7}, price: laterPrice);
    await shop.sell(sim.hub, {tea: 2});
    await SimStock.count(counter, sugar, 40);
    await StockRepository(sim.hub.db).writeOff(
      productId: (await SimShop.idOf(sim.hub, 'products', sugar))!,
      locationId: await SimStock.shop(sim.hub),
      qtyThousandths: 1000,
      reason: WriteOffReason.damaged,
      note: 'NOTE-OF-THE-SHOP',
    );
    await load(vanB, {sugar: 3});
    await shop.sell(counter, {sugar: 1});
    for (final device in [sim.hub, counter]) {
      final shifts = ShiftRepository(device.db);
      if (await shifts.current() == null) {
        final shift = await shifts.open(openingMinor: {'SYP': 5000});
        await shifts.cashIn(
          shiftId: shift.id,
          amountMinor: 700,
          currencyCode: 'SYP',
          reason: device == counter ? 'change' : 'NOTE-OF-THE-SHOP',
        );
      }
    }
    await sim.sync(counter);
  }

  Future<void> settle([Iterable<SimDevice>? devices]) async {
    for (var pass = 0; pass < 3; pass++) {
      for (final device in devices ?? sim.clients) {
        final result = await sim.sync(device);
        expect(result.refused, isNull, reason: device.name);
        expect(result.stuck, isEmpty, reason: device.name);
      }
    }
  }

  Future<void> atRest(SimDevice phone, String when) async {
    await settle();
    await FieldSim.expectSame(sim.hub, phone, when: when);
    await field.expectHoldsNothing(phone, when: when);
    await SimStock.expectSameShop(
      sim.hub,
      sim.clients.where((d) => !field.phones.contains(d.name)),
      when: when,
    );
  }

  Future<int> onVan(SimDevice device, int van, String product) async =>
      ((await device.db.rawQuery(
            'SELECT qty_thousandths AS n FROM stock_levels '
            'WHERE location_id = ? AND product_id = ?',
            [
              await placeOn(device, van),
              await SimShop.idOf(device, 'products', product),
            ],
          ))
              .firstOrNull?['n'] as int? ??
          0) ~/
      1000;

  test('the net catches what it should', () async {
    // An ordinary counter IS told all of it.
    field.phones.add('Counter');
    await shop.sell(sim.hub, {tea: 1});
    await sim.sync(counter);
    expect(field.leaks.join(), contains('says "$paidPrice"'));
    expect(field.leaks.join(), contains('invoice_items.cost_base_minor'));
    await SimPurchases.receive(sim.hub, supplier, {tea: 1});
    await sim.sync(counter);
    expect(field.leaks.join(), contains('"supplier_name'), reason: 'a table');
    field.phones.clear();
    field.leaks.clear();
    await settle();
    await expectLater(
      field.expectHoldsNothing(counter),
      throwsA(isA<TestFailure>()),
    );
  });

  test(
      'A NEW PHONE IS ADDED AS A DISTRIBUTOR\'S: its copy never had the '
      'costs, and a whole day passes without one', () async {
    await dayInTheShop();
    final phone = await distributor('Van A phone', vanA);
    await atRest(phone, 'just added');

    await load(vanA, {tea: 20, sugar: 5});
    await dayInTheShop();
    await sim.sync(phone);
    await receiveAll(phone);
    // Offline: it sells, one is brought back, one breaks, it pays for fuel.
    final sale = await shop.sell(phone, {tea: 3, sugar: 1});
    final wrong = await shop.sell(phone, {tea: 2});
    await shop.voidSale(phone, wrong.uuid);
    await shop.returnOf(phone, sale.uuid, {0: 1});
    await StockRepository(phone.db).writeOff(
      productId: (await SimShop.idOf(phone, 'products', tea))!,
      locationId: await placeOn(phone, vanA),
      qtyThousandths: 1000,
      reason: WriteOffReason.damaged,
    );
    expect(await onVan(phone, vanA, tea), 20 - 3 + 1 - 1);
    await dayInTheShop();
    await atRest(phone, 'after the day');
    expect(await onVan(sim.hub, vanA, tea), 17);
    await SimStock.expectGoodsLaw(sim.hub, [counter], when: 'after the day');
    expect(field.read, greaterThan(20));
  });

  test('THE MAIN DEVICE FILLS IN THE COSTS: the van\'s profit is known',
      () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    await sim.sync(phone);
    await receiveAll(phone);
    final sale = await shop.sell(phone, {tea: 3});
    await shop.returnOf(phone, sale.uuid, {0: 1});
    // Bought dearer before the phone is back: the sale costs what it did.
    await SimPurchases.receive(sim.hub, supplier, {tea: 1000},
        price: laterPrice);
    await atRest(phone, 'the sale is up');
    for (final device in [sim.hub, counter]) {
      final line = (await device.db.rawQuery(
        'SELECT t.* FROM invoice_items t JOIN invoices i '
        'ON i.id = t.invoice_id WHERE i.uuid = ?',
        [SyncSchema.uuidFromText(sale.uuid)],
      ))
          .single;
      expect(line['cost_base_minor'], paidPrice * 3, reason: device.name);
      expect(line['cost_currency_code'], 'SYP');
      final back = (await device.db.query('invoice_return_items')).single;
      expect(back['cost_base_minor'], paidPrice, reason: device.name);
      final moved = {
        for (final row in await device.db.query(
          'stock_movements',
          where: "type IN ('SALE', 'RETURN')",
        ))
          row['type']: row['value_base_minor'],
      };
      expect(moved, {'SALE': -paidPrice * 3, 'RETURN': paidPrice});
      expect(
        (await device.db.rawQuery(
          'SELECT COUNT(*) AS n FROM stock_movements '
          "WHERE value_base_minor IS NULL AND type != 'COST'",
        ))
            .single['n'],
        0,
        reason: '${device.name}: transfers received on the van too',
      );
    }
  });

  test(
      'A CUSTOMER BRINGS BACK ON THE ROAD what the shop had sold: the goods '
      'are in the van', () async {
    final phone = await distributor('Van phone', vanA);
    final sale = await shop.sell(sim.hub, {tea: 3});
    await settle([phone]);
    final uuid = sale.uuid;
    expect(await Ops14d.claimInvoice(sim, phone, uuid), isNull);
    final id = (await SimShop.idOf(phone, 'invoices', uuid))!;
    final line = (await phone.db.query('invoice_items',
            where: 'invoice_id = ?', whereArgs: [id]))
        .single;
    await InvoiceCorrectionRepository(phone.db, codeCipher: phone.cipher)
        .saveReturn(ReturnDraft(
      invoiceId: id,
      lines: [
        ReturnLineRequest(
          invoiceItemId: line['id']! as int,
          qtyThousandths: 1000,
        ),
      ],
    ));
    await atRest(phone, 'it is up');
    for (final device in [sim.hub, phone]) {
      final back = await device.db.rawQuery(
        'SELECT k.name FROM stock_movements m '
        'JOIN stock_locations k ON k.id = m.location_id '
        "WHERE m.type = 'RETURN'",
      );
      expect(back.single['name'], 'Van A', reason: device.name);
    }
  });

  test(
      'A COUNTER IS MADE A DISTRIBUTOR\'S PHONE: it sends what it has first, '
      'then it forgets — in its file too', () async {
    await dayInTheShop();
    await settle();
    await shop.sell(counter, {tea: 4});
    final shift = await ShiftRepository(counter.db).current();
    expect(shift, isNotNull);
    await LocationRepository(sim.hub.db)
        .setDeviceLocation(await number(counter), vanA);
    expect(
      await DeviceRepository(sim.hub.db)
          .setField(await number(counter), field: true),
      isTrue,
    );
    // What was on the wire before the greeting said so was not secret yet.
    await sim.sync(counter);
    field.phones.add('Counter');
    await dayInTheShop();
    await atRest(counter, 'a distributor\'s now');
    expect(
      (await sim.hub.db.rawQuery(
        'SELECT COUNT(*) AS n FROM invoices '
        'WHERE invoice_no / ${SyncSchema.numberSpan} = '
        '${await number(counter)}',
      ))
          .single['n'],
      greaterThanOrEqualTo(3),
      reason: 'the sale it had not sent is in',
    );
    // Its own drawer it keeps, and closes.
    final own = (await ShiftRepository(counter.db).current())!;
    expect(own.id, shift!.id);
    await ShiftRepository(counter.db).close(
      own.id,
      counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5700)],
    );
    await atRest(counter, 'its shift is closed');
  });

  test(
      'WHAT WAS DELETED LONG BEFORE it became a distributor\'s phone lies in '
      'its file until the next start, which rewrites it', () async {
    const names = ['Forgotten-Traders-1', 'Forgotten-Traders-2'];
    for (final name in names) {
      await SimPurchases.supplier(sim.hub, name);
    }
    await settle();
    await sim.hub.db.delete('suppliers', where: "name LIKE 'Forgotten%'");
    await settle();
    Future<Uint8List> file() async {
      await counter.db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      return File(counter.path).readAsBytes();
    }

    void expectNone(Uint8List bytes) =>
        FieldSim.expectClean(bytes, names, 'the file');
    // (Said first: else this test would prove nothing.)
    final before = await file();
    expect(() => expectNone(before), throwsA(isA<TestFailure>()));
    await DeviceRepository(sim.hub.db)
        .setField(await number(counter), field: true);
    await sim.sync(counter);
    field.phones.add('Counter');
    expect(await FieldPhone.mustForget(counter.db), isFalse);
    await atRest(counter, 'started again');
    expectNone(await file());
  });

  test('IT IS CUT WHILE IT FORGETS, and started again: it goes on', () async {
    await settle();
    final no = await number(counter);
    final repository = DeviceRepository(sim.hub.db);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    // The phone has heard of its van, and that it is a distributor's.
    await settle();
    await repository.setField(no, field: true);
    await counter.db.rawUpdate('UPDATE local_state SET paused = 1');
    await counter.db.rawUpdate(
      'UPDATE devices SET field_copy = 1 WHERE device_no = $no',
    );
    await counter.db.rawUpdate('UPDATE local_state SET paused = 0');
    expect(await FieldPhone.become(counter.db), isTrue);
    expect(await FieldPhone.mustForget(counter.db), isTrue);
    // Killed here; the next start goes on.
    await counter.restart();
    expect(await FieldPhone.mustForget(counter.db), isTrue);
    await FieldPhone.forget(counter.db, limit: 3);
    field.phones.add('Counter');
    await field.expectHoldsNothing(counter, when: 'started again');
    await atRest(counter, 'connected again');
  });

  test(
      'WHILE IT FORGETS somebody counts a line for a stocktake of the shop: '
      'the line goes up, and the phone forgets the rest all the same',
      () async {
    final take = StocktakeRepository(sim.hub.db);
    final open = await take.open(
      name: 'Shelves',
      locationId: await SimStock.shop(sim.hub),
      scope: StocktakeScope.all,
    );
    final no = await number(counter);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    await settle();
    // It knows what it is, and is killed before it has forgotten anything.
    expect(await FieldPhone.become(counter.db), isTrue);
    final uuid = await SimShop.uuidOf(sim.hub.db, 'stocktakes', open);
    await StocktakeRepository(counter.db).count(
      (await SimShop.idOf(counter, 'stocktakes', uuid))!,
      productId: (await SimShop.idOf(counter, 'products', tea))!,
      countedThousandths: 9000,
    );
    await DeviceRepository(sim.hub.db).setField(no, field: true);
    field.phones.add('Counter');
    await atRest(counter, 'after the line');
    expect(await sim.hub.db.query('stocktake_lines'), hasLength(1));
    expect(await counter.db.query('stocktake_lines'), isEmpty);
    expect(await counter.db.query('stocktakes'), isEmpty);
  });

  test(
      'THE MAIN DEVICE IS GONE, and the counter that takes over never heard '
      'that the phone is an ordinary one again: the phone is a '
      'distributor\'s once more and keeps nothing it may not hold', () async {
    final second = await sim.join('Phone 2');
    final no = await number(second);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    await DeviceRepository(sim.hub.db).setField(no, field: true);
    await settle();
    await dayInTheShop();
    // Only the phone hears it.
    await DeviceRepository(sim.hub.db).setField(no, field: false);
    await settle([second]);
    await SimStock.expectSameShop(sim.hub, [second], when: 'whole again');
    await HubChange.promote(counter.db, approvedBy: 'Owner');
    final old = sim.hub;
    sim.hub = counter;
    sim.clients.remove(counter);
    field.phones.add('Phone 2');
    try {
      await HubMoves.follow(sim, second, counter, Random(1), (_) {});
      for (var i = 0; i < 3; i++) {
        await sim.sync(second);
      }
      expect(await FieldPhone.isOne(second.db), isTrue);
      await FieldSim.expectSame(counter, second, when: 'the new main device');
      await field.expectHoldsNothing(second, when: 'the new main device');
    } finally {
      await old.close();
    }
  });

  test('IT IS AN ORDINARY COUNTER AGAIN: everything comes back', () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    await sim.sync(phone);
    await receiveAll(phone);
    await shop.sell(phone, {tea: 3});
    await atRest(phone, 'a distributor\'s');
    final no = await number(phone);
    // Sold before it hears of the change.
    await shop.sell(phone, {tea: 1});
    await DeviceRepository(sim.hub.db).setField(no, field: false);
    field.phones.clear();
    for (var i = 0; i < 3; i++) {
      await sim.syncThroughCuts(phone);
    }
    await settle();
    await SimStock.expectSameShop(sim.hub, sim.clients, when: 'full again');
    expect(await FieldPhone.holdsLess(phone.db), isFalse);
    expect(
      (await phone.db.query('invoice_items'))
          .where((r) => r['cost_base_minor'] == null),
      isEmpty,
    );
    // And what it sells now it costs itself.
    await shop.sell(phone, {tea: 1});
    await settle();
    await SimStock.expectSameShop(sim.hub, sim.clients, when: 'it sells');
    await SimPurchases.expectPurchaseLaw(sim.hub, sim.clients);
  });

  test('ANOTHER VAN: it holds that one, and no longer the one before',
      () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    await load(vanB, {sugar: 8});
    await sim.sync(phone);
    await receiveAll(phone);
    await atRest(phone, 'van A');
    expect(await onVan(phone, vanA, tea), 20);
    expect(await onVan(phone, vanB, sugar), 0);
    await LocationRepository(sim.hub.db)
        .setDeviceLocation(await number(phone), vanB);
    await atRest(phone, 'van B');
    expect(await onVan(phone, vanA, tea), 0);
    await receiveAll(phone);
    await atRest(phone, 'van B, received');
    expect(await onVan(phone, vanB, sugar), 8);
    expect(await onVan(sim.hub, vanA, tea), 20);
    // An ordinary counter again: its stock is the shop's, row for row —
    // also for the van it was given for a moment (chaos seed 31166).
    final no = await number(phone);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    await sim.sync(phone);
    await DeviceRepository(sim.hub.db).setField(no, field: false);
    field.phones.clear();
    await settle();
    expect(await SimStock.levels(phone.db), await SimStock.levels(sim.hub.db));
  });

  test(
      'CUTS AND COMPARISONS: a random connection, a position the log no '
      'longer reaches, a new epoch — nothing slips through', () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    for (var round = 0; round < 4; round++) {
      await dayInTheShop();
      await shop.sell(phone, {tea: 1});
      await sim.syncThroughCuts(phone);
    }
    await atRest(phone, 'through cuts');
    // Its position lies below what the log still holds.
    await dayInTheShop();
    await settle([counter]);
    await SyncRepository(sim.hub.db).compact(keepFor: Duration.zero);
    await atRest(phone, 'behind the floor');
    await dayInTheShop();
    await sim.raiseEpoch();
    await shop.sell(phone, {tea: 1});
    await atRest(phone, 'a new epoch');
    // "Check everything against the main device".
    final check = await sim.sync(phone, check: true);
    expect(check.reconciled, isNotNull);
    await atRest(phone, 'everything checked');
  });

  test('IT IS NEVER MADE THE MAIN DEVICE, and never handed one', () async {
    final phone = await distributor('Van A phone', vanA);
    final no = await number(phone);
    Future<void> refused(String when) async {
      await expectLater(
        HubChange.promote(phone.db, approvedBy: 'Owner'),
        throwsA(isA<FieldPhoneException>()),
        reason: when,
      );
      await expectLater(
        HubChange.startMove(sim.hub.db, no, approvedBy: 'Owner'),
        throwsA(isA<MoveNotPossibleException>()),
        reason: when,
      );
      expect((await phone.identity()).role, DeviceRole.client);
      expect(await HubChange.moving(sim.hub.db), isNull);
    }

    await refused('a distributor\'s phone');
    await atRest(phone, 'after the attempts');
    // An ordinary one again — not before it has everything back.
    await DeviceRepository(sim.hub.db).setField(no, field: false);
    await refused('it has not got everything yet');
    field.phones.clear();
    await settle();
    await HubChange.promote(phone.db, approvedBy: 'Owner');
    expect((await phone.identity()).role, DeviceRole.hub);
  });

  test(
      'THE MAIN DEVICE IS GONE: a counter with an old copy takes over, which '
      'never heard that the phone is a distributor\'s', () async {
    final second = await sim.join('Phone 2');
    await settle();
    final no = await number(second);
    await DeviceRepository(sim.hub.db).setField(no, field: true);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    await sim.sync(second);
    await sim.sync(second);
    field.phones.add('Phone 2');
    await field.expectHoldsNothing(second);
    await shop.sell(second, {tea: 1});
    // The counter was not there in the meantime.
    expect(
      (await counter.db.query('devices', where: 'device_no = $no'))
          .single['field_copy'],
      0,
    );
    final old = sim.hub;
    await HubChange.promote(counter.db, approvedBy: 'Owner');
    sim.hub = counter;
    sim.clients.remove(counter);
    await HubMoves.followOverCode(sim, second, counter);
    await atRest(second, 'follows the new main device');
    expect(
      (await counter.db.query('devices', where: 'device_no = $no'))
          .single['field_copy'],
      1,
    );
    // The sale it had not sent is costed by the new main device.
    expect(
      (await counter.db.query('invoice_items'))
          .where((r) => r['cost_base_minor'] == null),
      isEmpty,
    );
    // The old main device comes back and hands in.
    await SimPurchases.receive(old, supplier, {tea: 9}, price: laterPrice);
    expect(await HubMoves.tell(sim, counter, old), isTrue);
    await HubChange.retireReplaced(old.db);
    await sim.sync(old);
    await atRest(second, 'the old main device handed in');
    await old.close();
  });

  for (final ended in [false, true]) {
    test(
      'THE MAIN DEVICE IS GONE, and only the distributor\'s phone still knows '
      'some sales of the shop: their goods leave the shelf on the new main '
      'device as well'
      '${ended ? ' — which makes the phone an ordinary counter before the two '
          'have compared (chaos seed 31166)' : ''}', () async {
    final second = await sim.join('Phone 2');
    await settle();
    final no = await number(second);
    // Made while it was an ordinary counter, and by the main device: the
    // other counter was away.
    await shop.sell(second, {tea: 2, sugar: 1});
    await shop.sell(sim.hub, {tea: 3});
    final voided = await shop.sell(sim.hub, {sugar: 5});
    await InvoiceCorrectionRepository(sim.hub.db).voidInvoice(
      (await SimShop.idOf(sim.hub, 'invoices', voided.uuid))!,
      reason: 'x',
    );
    await sim.sync(second);
    await DeviceRepository(sim.hub.db).setField(no, field: true);
    await LocationRepository(sim.hub.db).setDeviceLocation(no, vanA);
    await sim.sync(second);
    await sim.sync(second);
    field.phones.add('Phone 2');
    await field.expectHoldsNothing(second);
    expect(
      await second.db.query('stock_movements', where: "type = 'SALE'"),
      isEmpty,
    );
    Future<List<Map<String, Object?>>> moved(SimDevice device) =>
        device.db.rawQuery(
          'SELECT hex(m.uuid) AS id, m.type, m.moved_at, m.qty_thousandths, '
          'm.doc_no, hex(i.uuid) AS sale, hex(p.uuid) AS product '
          'FROM stock_movements m '
          'JOIN invoices i ON i.id = m.invoice_id '
          'JOIN products p ON p.id = m.product_id ORDER BY hex(m.uuid)',
        );
    final before = await moved(sim.hub);
    expect(before, hasLength(5));
    expect(await moved(counter), isEmpty);

    final old = sim.hub;
    await HubChange.promote(counter.db, approvedBy: 'Owner');
    sim.hub = counter;
    sim.clients.remove(counter);
    await HubMoves.followOverCode(sim, second, counter);
    if (ended) {
      // (It led the shop once before, and knows the phone as one.)
      await DeviceRepository(counter.db).setField(no, field: true);
      await SyncStore(counter.db).write(FieldCopy.viewKey(no), 'field:before');
      await DeviceRepository(counter.db).setField(no, field: false);
      field.phones.clear();
      await settle();
      expect(await FieldPhone.holdsLess(second.db), isFalse);
      expect(await moved(second), before);
      expect(await SimStock.levels(second.db), await SimStock.levels(counter.db));
    } else {
      await atRest(second, 'follows the new main device');
    }
    // (What the main device's own sales had cost went with it: unknown, not
    // guessed. The phone's own are costed again.)
    expect(await moved(counter), before);
    expect(await SimStock.of(counter, tea), 95);
    await old.close();
    });
  }

  test(
      'THE MAIN DEVICE IS GONE, and the counter that takes over holds the '
      'phone for the van it had before: what the phone brings back of the '
      'other van stays in the shop and leaves the phone (chaos seed 31220)',
      () async {
    final phone = await distributor('Van phone', vanA);
    await atRest(phone, 'van A');
    // The counter is away from here on.
    await LocationRepository(sim.hub.db)
        .setDeviceLocation(await number(phone), vanB);
    await load(vanB, {sugar: 8});
    await sim.sync(phone);
    await receiveAll(phone);
    await sim.sync(phone);
    await sim.sync(phone);
    expect(await onVan(phone, vanB, sugar), 8);
    expect(await onVan(counter, vanB, sugar), 0);

    final old = sim.hub;
    await HubChange.promote(counter.db, approvedBy: 'Owner');
    sim.hub = counter;
    sim.clients.remove(counter);
    await HubMoves.followOverCode(sim, phone, counter);
    await atRest(phone, 'follows the new main device');
    expect(await onVan(counter, vanB, sugar), 8);
    expect(await onVan(phone, vanB, sugar), 0);
    // And in van B again, everything of it is back.
    await LocationRepository(counter.db)
        .setDeviceLocation(await number(phone), await placeOn(counter, vanB));
    await atRest(phone, 'van B again');
    expect(await onVan(phone, vanB, sugar), 8);
    await old.close();
  });

  test(
      'AN EXPENSE OF ITS OWN THAT IS CORRECTED IN THE SHOP leaves the phone; '
      'one paid from its drawer stays with its shift (chaos seed 30330)',
      () async {
    final phone = await distributor('Van A phone', vanA);
    Future<String> spend({int? shift}) async {
      final category = (await phone.db.query('expense_categories', limit: 1))
          .single['id']! as int;
      final id = await phone.db.insert('expenses', {
        'category_id': category,
        'amount_minor': 300,
        'currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'amount_base_minor': 300,
        'spent_at': DateTime.now().millisecondsSinceEpoch,
        'from_drawer': shift == null ? 0 : 1,
        'shift_id': shift,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      });
      return SimShop.uuidOf(phone.db, 'expenses', id);
    }

    final fuel = await spend();
    final shift = await ShiftRepository(phone.db).open();
    final drawer = await spend(shift: shift.id);
    await atRest(phone, 'made on the phone');
    for (final uuid in [fuel, drawer]) {
      await sim.hub.db.update(
        'expenses',
        {
          'amount_minor': 400,
          'amount_base_minor': 400,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(uuid)],
      );
    }
    await atRest(phone, 'corrected in the shop');
    final left = await phone.db.query('expenses');
    expect(left, hasLength(1));
    expect(SyncSchema.uuidText(left.single['uuid']), drawer);
    expect(left.single['amount_minor'], 400);
    expect(await sim.hub.db.query('expenses'), hasLength(2));
  });

  test('REMOVED, AND IT HANDS IN: its work comes, nothing goes out', () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    await sim.sync(phone);
    await receiveAll(phone);
    final sale = await shop.sell(phone, {tea: 3});
    await dayInTheShop();
    final no = await Ops14d.removeDevice(sim, phone);
    await dayInTheShop();
    // (Cut on the way, twice.)
    await sim.sync(phone, cutAfter: 1);
    await sim.sync(phone, cutAfter: 2);
    final result = await sim.sync(phone);
    expect(result.handedIn, isTrue);
    expect(await Ops14d.isRetired(sim.hub.db, no), isTrue);
    await field.expectHoldsNothing(phone, when: 'handed in');
    final line = (await sim.hub.db.rawQuery(
      'SELECT t.cost_base_minor FROM invoice_items t JOIN invoices i '
      'ON i.id = t.invoice_id WHERE i.uuid = ?',
      [SyncSchema.uuidFromText(sale.uuid)],
    ))
        .single;
    expect(line['cost_base_minor'], isNotNull);
    sim.clients.remove(phone);
    // Added again without a word about it: it is still what it was. It
    // starts from a new copy.
    await phone.close();
  });

  test('A NEW PHONE TAKES ITS PLACE: a distributor\'s as well, in the van',
      () async {
    final phone = await distributor('Van A phone', vanA);
    await load(vanA, {tea: 20});
    await sim.sync(phone);
    await receiveAll(phone);
    await shop.sell(phone, {tea: 3});
    await settle();
    field.phones.add('New phone');
    final fresh = await sim.join('New phone', replaces: await number(phone));
    sim.clients.remove(phone);
    await atRest(fresh, 'in its place');
    expect(await onVan(fresh, vanA, tea), 17);
    await phone.close();
  });

  test('a year\'s duplicates are not merged on it', () async {
    final phone = await distributor('Van A phone', vanA);
    final twin = await shop.product(sim.hub, 'tea');
    await sim.sync(phone);
    await expectLater(
      ProductMergeRepository(phone.db).merge(
        keepId: (await SimShop.idOf(phone, 'products', tea))!,
        mergeIds: [(await SimShop.idOf(phone, 'products', twin))!],
      ),
      throwsA(isA<HubOnlyException>()),
    );
  });

  test('IT LEAVES THE SHOP: a phone of its own, with nothing withheld in it',
      () async {
    final phone = await distributor('Van A phone', vanA);
    await settle();
    await DeviceRepository(phone.db).leaveShop();
    await field.expectHoldsNothing(phone, when: 'on its own');
    expect(await FieldPhone.isOne(phone.db), isFalse);
    expect(await SyncStore(phone.db).read(FieldPhone.forgetKey), isNull);
    // It writes every table again.
    expect(
      await phone.db.insert('suppliers', {
        'name': 'Mine',
        'name_norm': 'mine',
        'created_at': 1,
        'updated_at': 1,
      }),
      greaterThan(0),
    );
    sim.clients.remove(phone);
    await phone.close();
  });
}
