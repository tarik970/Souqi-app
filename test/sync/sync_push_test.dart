import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'simulator.dart';

/// A CLIENT'S WORK GOES UP TO THE HUB (app 1.4b), against the simulator:
/// the app's own sessions over links in memory, between real database
/// files.
///
/// What must hold: a sale is never lost and never there twice, whatever is
/// cut, repeated or late; two devices that changed the same thing end up
/// with the same thing, and the audit log says what lost; a client forgets
/// a line only when the Hub has said that it has it.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice c2;
  late SimDevice c3;

  setUp(() async {
    sim = await Sim.open();
    c2 = await sim.join('Counter 2');
    c3 = await sim.join('Counter 3');
  });
  tearDown(() => sim.close());

  Database hub() => sim.hub.db;

  /// The next number of [counter] on the device of [txn].
  Future<int> nextNo(DatabaseExecutor txn, String counter) async {
    final updated = await txn.rawUpdate(
      'UPDATE counters SET value = value + 1 WHERE name = ?',
      [counter],
    );
    if (updated == 0) await txn.insert('counters', {'name': counter, 'value': 1});
    return (await txn.query('counters', where: 'name = ?', whereArgs: [counter]))
        .single['value']! as int;
  }

  int now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// A sale on [device] with [lines] lines; on credit when [customer].
  Future<Map<String, Object?>> sell(
    SimDevice device, {
    int? product,
    int? customer,
    int lines = 1,
    int total = 1000,
  }) async {
    final id = await device.db.transaction((txn) async {
      final no = await nextNo(txn, 'invoice_no');
      final invoice =
          await insertInvoice(txn, invoiceNo: no, subtotalMinor: total);
      if (customer != null) {
        await txn.update('invoices', {'customer_id': customer},
            where: 'id = ?', whereArgs: [invoice]);
      }
      for (var i = 0; i < lines; i++) {
        await insertInvoiceItem(
          txn,
          invoiceId: invoice,
          productId: product,
          sortOrder: i,
        );
      }
      if (customer != null) {
        await txn.insert('debt_transactions', {
          'customer_id': customer,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': total,
          'invoice_id': invoice,
          'invoice_no': no,
          'created_at': now(),
          'recorded_at': now(),
        });
      }
      return invoice;
    });
    return (await device.db.query('invoices', where: 'id = ?', whereArgs: [id]))
        .single;
  }

  Future<Map<String, Object?>?> byUuid(
    Database db,
    String table,
    Object? uuid,
  ) async {
    final rows = await db.query(table, where: 'uuid = ?', whereArgs: [uuid]);
    return rows.isEmpty ? null : rows.single;
  }

  /// This device's id of the row another device knows as [row].
  Future<int> idOn(Database db, String table, Database from, int id) async {
    final uuid = (await from.query(table,
            columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
        .single['uuid'];
    return (await byUuid(db, table, uuid))!['id']! as int;
  }

  Future<int> balance(Database db, Object? customerUuid) async =>
      ((await db.rawQuery(
        'SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) AS b '
        'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
        'WHERE c.uuid = ?',
        [customerUuid],
      ))
              .first['b']! as int);

  Future<List<Map<String, Object?>>> notes(Database db, String action) async => [
        for (final row in await db.query('audit_log',
            where: 'action = ?', whereArgs: [action], orderBy: 'id'))
          {
            ...row,
            'details': row['details'] == null
                ? const <String, Object?>{}
                : (jsonDecode(row['details']! as String) as Map)
                    .cast<String, Object?>(),
          },
      ];

  /// Everybody sends and takes until nothing moves, and then every device
  /// holds the same shop and nothing waits anywhere.
  Future<void> settle([List<SimDevice>? devices]) async {
    final all = devices ?? [c2, c3];
    for (var pass = 0;; pass++) {
      var moved = 0;
      for (final device in all) {
        final result = await sim.sync(device);
        expect(result.refused, isNull, reason: device.name);
        expect(result.caughtUp, isTrue, reason: device.name);
        expect(result.stuck, isEmpty, reason: device.name);
        moved += result.pushed + result.changed;
      }
      if (moved == 0) break;
      expect(pass, lessThan(8), reason: 'the shop comes to rest');
    }
    final shop = await shopRows(sim.hub);
    for (final device in all) {
      final mine = await shopRows(device);
      for (final table in SyncSchema.tables) {
        expect(mine[table]!.keys.toSet(), shop[table]!.keys.toSet(),
            reason: '${device.name} — $table: the same rows');
        for (final MapEntry(key: uuid, value: row) in shop[table]!.entries) {
          expect(mine[table]![uuid], row,
              reason: '${device.name} — $table $uuid');
        }
      }
      expect(await SyncOutbox(device.db).isEmpty, isTrue, reason: device.name);
      expect(await SyncStore(device.db).pendingCount(), 0);
      expect(
        await SyncReceiver.waitingCount(
          hub(),
          (await device.identity()).deviceNo,
        ),
        0,
      );
      expect(await device.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect((await device.db.query('local_state')).single['paused'], 0);
    }
    expect(await hub().rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect((await hub().query('local_state')).single['paused'], 0);
  }

  group('a counter\'s work goes up', () {
    test('a sale made while the Hub is away reaches it as it was made — its '
        'number, its place in the device\'s series, its lines — and the '
        'other counter; the device forgets its lines only when the Hub has '
        'them, and is not sent its own sale back', () async {
      final tea = await insertProduct(hub(), name: 'Tea');
      await settle();

      final sync = SyncRepository(c2.db);
      final sold = await sell(c2, product: await idOn(c2.db, 'products', hub(), tea));
      expect(sold['invoice_no'], 1000000001);
      expect(sold['series_no'], 1);
      expect(sold['series_prefix'], 'B');
      // Unsent: one record (the sale), two rows (it and its line).
      final unsent = await sync.pendingUploads();
      expect(unsent.records, 1);
      expect(unsent.lines, 2);
      expect(unsent.shown, 1);
      expect(await SyncOutbox.isPrivate(c2.db, 'invoices', sold['uuid']), isTrue);
      expect(await hub().query('invoices'), isEmpty);

      final up = await sim.sync(c2);
      expect(up.caughtUp, isTrue);
      expect(up.pushed, 2);
      // Nothing came back: the Hub holds exactly what the device sent.
      expect(up.changed, 0);

      final onHub = (await byUuid(hub(), 'invoices', sold['uuid']))!;
      for (final column in const [
        'invoice_no',
        'series_no',
        'series_prefix',
        'total_minor',
        'created_at',
        'device_id',
        'row_version',
        'updated_at',
      ]) {
        expect(onHub[column], sold[column], reason: column);
      }
      final line = (await hub().query('invoice_items',
              where: 'invoice_id = ?', whereArgs: [onHub['id']]))
          .single;
      expect(line['product_id'], tea, reason: 'the Hub\'s own id of the product');
      // The Hub's log says whose change it was.
      final logged = await hub().query('change_log',
          where: 'tbl = ? AND row_uuid = ?',
          whereArgs: [SyncSchema.tableNo['invoices'], sold['uuid']]);
      expect(logged.single['device_no'], 1);

      // The device has nothing left, and knows it.
      expect((await sync.pendingUploads()).isEmpty, isTrue);
      expect(await sync.changeCount(), 0);
      expect(await SyncOutbox.isPrivate(c2.db, 'invoices', sold['uuid']), isFalse);
      expect(await SyncStore(c2.db).readInt(SyncStore.lastPushAt), greaterThan(0));
      // …and so does the Hub's list of devices.
      final known = (await DeviceRepository(hub()).devices())
          .singleWhere((d) => d.deviceNo == 1);
      expect(known.pendingUploads, 0);
      expect(known.lastSyncAt, isNotNull);

      // The other counter gets the sale from the Hub.
      expect(await c3.db.query('invoices'), isEmpty);
      final down = await sim.sync(c3);
      expect(down.changed, 2);
      expect((await byUuid(c3.db, 'invoices', sold['uuid']))!['invoice_no'],
          1000000001);
      await settle();
    });

    test('everything a counter does goes up: a sale on credit, a payment '
        'with its receipt number, a return, a void, an expense, a shift '
        'with its cash and its count, a new product with a package and a '
        'level price, a new customer, the audit lines', () async {
      final unit = await insertUnit(hub());
      final tea = await insertProduct(hub(), name: 'Tea', unitId: unit);
      final ahmad = await insertCustomer(hub());
      final rent = await hub()
          .insert('expense_categories', {'name': 'Rent', 'created_at': now()});
      await settle();

      final db = c2.db;
      final teaHere = await idOn(db, 'products', hub(), tea);
      final ahmadHere = await idOn(db, 'customers', hub(), ahmad);
      final ahmadUuid = (await db.query('customers',
              where: 'id = ?', whereArgs: [ahmadHere]))
          .single['uuid'];

      // A shift, with money in the drawer.
      final shifts = ShiftRepository(db);
      final shift = await shifts.open(openingMinor: {'SYP': 5000});
      await shifts.cashIn(
        shiftId: shift.id,
        amountMinor: 700,
        currencyCode: 'SYP',
        reason: 'change',
      );
      // A sale on credit, a payment against it.
      final credit = await sell(c2, product: teaHere, customer: ahmadHere, total: 3000);
      final payment = await DebtRepository(db).recordPayment(
        customerId: ahmadHere,
        amountMinor: 1200,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );
      expect(payment.receiptNo! ~/ SyncSchema.numberSpan, 1,
          reason: 'a receipt number of this device\'s block');
      // A cash sale, voided; another one, partly returned.
      final mistake = await sell(c2, product: teaHere);
      await InvoiceCorrectionRepository(db)
          .voidInvoice(mistake['id']! as int, reason: 'wrong customer');
      final kept = await sell(c2, product: teaHere, lines: 2);
      await db.transaction((txn) async {
        final no = await nextNo(txn, 'return_no');
        final item = (await txn.query('invoice_items',
                where: 'invoice_id = ?', whereArgs: [kept['id']]))
            .first;
        final doc = await txn.insert('invoice_returns', {
          'return_no': no,
          'invoice_id': kept['id'],
          'invoice_no': kept['invoice_no'],
          'created_at': now(),
          'currency_code': 'SYP',
          'base_currency_code': 'SYP',
          'rate_num': 1,
          'rate_den': 1,
          'refund_minor': 1000,
          'refund_base_minor': 1000,
          'refund_method': 'CASH',
          'cash_minor': 1000,
        });
        await txn.insert('invoice_return_items', {
          'return_id': doc,
          'invoice_item_id': item['id'],
          'product_name': 'Sugar',
          'product_name_norm': 'sugar',
          'kind': 'GOODS',
          'qty_thousandths': 1000,
          'gross_minor': 1000,
          'refund_minor': 1000,
        });
      });
      // An expense in one of the shop's categories.
      await db.insert('expenses', {
        'category_id': await idOn(db, 'expense_categories', hub(), rent),
        'amount_minor': 300,
        'currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'amount_base_minor': 300,
        'spent_at': now(),
        'created_at': now(),
        'updated_at': now(),
      });
      // A product of the counter's own making, with a package and a price
      // for a level; a customer.
      final coffee = await insertProduct(db, name: 'Coffee', code: 'CF');
      await db.insert('product_packages', {
        'product_id': coffee,
        'unit_id': await idOn(db, 'units', hub(), unit),
        'factor_thousandths': 12000,
        'price_minor': 11000,
        'round_price': 0,
        'sort_order': 0,
        'created_at': now(),
      });
      await db.insert('product_level_prices',
          {'product_id': coffee, 'level_id': 2, 'price_minor': 900});
      await insertCustomer(db, name: 'Salma');
      // The shift is counted and closed.
      await shifts.close(
        shift.id,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5700)],
      );

      await settle();

      // On the Hub: all of it, linked the Hub's way.
      expect(await hub().query('invoices'), hasLength(3));
      expect(await hub().query('invoice_returns'), hasLength(1));
      expect(await hub().query('invoice_return_items'), hasLength(1));
      expect(await hub().query('expenses'), hasLength(1));
      expect((await byUuid(hub(), 'invoices', mistake['uuid']))!['voided_at'],
          isNotNull);
      expect(await balance(hub(), ahmadUuid), 1800);
      expect(await balance(c3.db, ahmadUuid), 1800);
      final receipt = (await hub().query('debt_transactions',
              where: 'receipt_no IS NOT NULL'))
          .single;
      expect(receipt['receipt_no'], payment.receiptNo);
      final debt = (await hub().query('debt_transactions',
              where: "type = 'DEBT'"))
          .single;
      expect(debt['invoice_id'],
          (await byUuid(hub(), 'invoices', credit['uuid']))!['id']);
      final closed = (await hub().query('shifts')).single;
      expect(closed['closed_at'], isNotNull);
      expect(closed['opened_device_id'], '1');
      expect(
        await hub().query('shift_cash',
            where: 'shift_id = ?', whereArgs: [closed['id']]),
        isNotEmpty,
      );
      expect(await hub().query('cash_movements'), hasLength(1));
      final coffeeOnHub =
          (await hub().query('products', where: "name = 'Coffee'")).single;
      expect(coffeeOnHub['code'], 'CF');
      expect(
        await hub().query('product_packages',
            where: 'product_id = ?', whereArgs: [coffeeOnHub['id']]),
        hasLength(1),
      );
      expect(
        await hub().query('product_level_prices',
            where: 'product_id = ?', whereArgs: [coffeeOnHub['id']]),
        hasLength(1),
      );
      expect(await hub().query('customers', where: "name = 'Salma'"),
          hasLength(1));
      // The counter's audit lines are in the shop's audit log.
      expect(await notes(hub(), 'INVOICE_VOID'), hasLength(1));
      expect(await notes(c3.db, 'INVOICE_VOID'), hasLength(1));
    });

    test('a paper goes up whole: however small the batches, the Hub never '
        'holds a sale without its lines and its entry in the ledger — nor a '
        'line before the product it was typed in for', () async {
      final ahmad = await insertCustomer(hub());
      await settle();
      final ahmadHere = await idOn(c2.db, 'customers', hub(), ahmad);
      // A product typed in at the till, sold, and priced again later: it
      // travels at that later line.
      final typed = await insertProduct(c2.db, name: 'Typed in');
      for (var i = 0; i < 6; i++) {
        await sell(c2, product: typed, customer: ahmadHere, lines: 3);
      }
      await c2.db.update('products', {'price_minor': 1234},
          where: 'id = ?', whereArgs: [typed]);

      c2.pushLimit = 1;
      var batches = 0;
      while (true) {
        final batch = await sim.nextBatch(c2);
        if (batch.rows.isEmpty) break;
        final result = await sim.deliver(c2, batch);
        expect(result.applied, isTrue);
        expect(result.waiting, 0, reason: 'nothing arrives before its parent');
        await SyncOutbox(c2.db)
            .acknowledge(result.to, head: batch.head, sent: batch);
        batches++;
        // After every batch: every sale on the Hub is whole.
        for (final invoice in await hub().query('invoices')) {
          expect(
            await hub().query('invoice_items',
                where: 'invoice_id = ? AND product_id IS NOT NULL',
                whereArgs: [invoice['id']]),
            hasLength(3),
            reason: 'batch $batches: sale ${invoice['invoice_no']}',
          );
          expect(
            await hub().query('debt_transactions',
                where: 'invoice_id = ?', whereArgs: [invoice['id']]),
            hasLength(1),
            reason: 'batch $batches: the debt of ${invoice['invoice_no']}',
          );
        }
      }
      expect(await hub().query('invoices'), hasLength(6));
      expect(batches, greaterThan(1));
      await settle();
    });
  });

  group('whatever is cut, repeated or late', () {
    test('the Hub\'s answer is lost: the device still holds its lines, the '
        'next connection learns where the Hub is, and the sale is on the '
        'Hub once', () async {
      for (var i = 0; i < 4; i++) {
        await sell(c2);
      }
      // All four in one batch.
      c2.pushLimit = 100;
      final cut = await sim.sync(
        c2,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck,
      );
      expect(cut.cut, isTrue);
      expect(cut.caughtUp, isFalse);
      // The Hub wrote it; the device does not know.
      expect(await hub().query('invoices'), hasLength(4));
      expect((await SyncRepository(c2.db).pendingUploads()).records, 4);

      final again = await sim.sync(c2);
      expect(again.caughtUp, isTrue);
      expect(again.pushed, 0, reason: 'nothing had to be sent again');
      expect(await hub().query('invoices'), hasLength(4));
      expect(await hub().query('invoice_items'), hasLength(4));
      expect((await SyncRepository(c2.db).pendingUploads()).isEmpty, isTrue);
      await settle();
    });

    test('a batch that arrives twice, or out of its turn, writes nothing: '
        'the Hub says where it is', () async {
      for (var i = 0; i < 6; i++) {
        await sell(c2);
      }
      c2.pushLimit = 4;
      final first = await sim.nextBatch(c2);
      final done = await sim.deliver(c2, first);
      expect(done.applied, isTrue);
      expect(done.written, first.rows.length);
      final head = await SyncRepository(hub()).head();
      final rows = (await hub().query('invoices')).length;

      // The same batch again (the answer was lost, the device retried).
      final twice = await sim.deliver(c2, first);
      expect(twice.applied, isFalse);
      expect(twice.to, first.upTo);
      // A batch that does not continue from where the Hub is.
      final astray = await sim.deliver(
        c2,
        PushBatch(
          from: first.upTo + 3,
          upTo: first.upTo + 9,
          head: first.head,
          cursor: first.cursor,
          rows: first.rows,
        ),
      );
      expect(astray.applied, isFalse);
      expect(astray.to, first.upTo);
      expect(await SyncRepository(hub()).head(), head);
      expect(await hub().query('invoices'), hasLength(rows));

      // The device connects: it is told where the Hub is and sends the rest.
      final rest = await sim.sync(c2);
      expect(rest.caughtUp, isTrue);
      expect(await hub().query('invoices'), hasLength(6));
      expect(await hub().query('invoice_items'), hasLength(6));
      // An old batch turns up once more, long after.
      expect((await sim.deliver(c2, first)).applied, isFalse);
      expect(await hub().query('invoices'), hasLength(6));
      await settle();
    });

    test('the Hub\'s app dies in the middle of an upload: what it had '
        'written is there, what it had not is sent again, nothing twice',
        () async {
      for (var i = 0; i < 9; i++) {
        await sell(c2);
      }
      c2.pushLimit = 4;
      // Two batches are written; the answer to the second never leaves.
      var acks = 0;
      await sim.sync(
        c2,
        cutHubBefore: (m) => m.type == SyncMessageType.pushAck && ++acks == 2,
      );
      await sim.hub.restart();
      final written = (await hub().query('invoices')).length;
      expect(written, inInclusiveRange(1, 8));
      final position = (await hub().query('sync_peers',
              where: 'device_no = 1'))
          .single['pushed_seq']! as int;
      expect(position, greaterThan(0),
          reason: 'the Hub\'s place in the device\'s log outlives its app');

      // Cut again and again, from either side, until it gets through.
      final result = await sim.syncThroughCuts(c2);
      expect(result.caughtUp, isTrue);
      expect(await hub().query('invoices'), hasLength(9));
      expect(await hub().query('invoice_items'), hasLength(9));
      await settle();
    });

    test('removed in the middle of an upload: what the Hub had is whole and '
        'stays, the rest is handed in at the next connection (app 1.4.3) '
        'and the phone is refused from then on; the owner was shown how '
        'much was pending, and the audit log keeps the number', () async {
      final ahmad = await insertCustomer(hub());
      await settle();
      final ahmadHere = await idOn(c2.db, 'customers', hub(), ahmad);
      for (var i = 0; i < 8; i++) {
        await sell(c2, customer: ahmadHere, lines: 2);
      }
      c2.pushLimit = 2;
      // Hello and two batches leave the phone; then the line is gone.
      await sim.sync(c2, cutClientAfter: 3);
      final onHub = await hub().query('invoices');
      expect(onHub.length, inInclusiveRange(1, 7));
      for (final invoice in onHub) {
        expect(
          await hub().query('invoice_items',
              where: 'invoice_id = ?', whereArgs: [invoice['id']]),
          hasLength(2),
        );
        expect(
          await hub().query('debt_transactions',
              where: 'invoice_id = ?', whereArgs: [invoice['id']]),
          hasLength(1),
        );
      }
      final unsent = await SyncRepository(c2.db).pendingUploads();
      expect(unsent.records, greaterThan(0));

      // What the owner sees before they confirm.
      final devices = DeviceRepository(hub());
      final known = (await devices.devices()).singleWhere((d) => d.deviceNo == 1);
      expect(known.pendingUploads, greaterThan(0));
      expect(await devices.revoke(1, unsent: known.pendingUploads), isTrue);
      final lost = (await notes(hub(), 'DEVICE_UNSENT_LOST')).single;
      expect((lost['details']! as Map)['count'], known.pendingUploads);
      expect((lost['details']! as Map)['device_name'], 'Counter 2');

      // It cannot leave the shop without being told what that means.
      await expectLater(
        DeviceRepository(c2.db).leaveShop(),
        throwsA(isA<UnsentWorkException>()
            .having((e) => e.unsent.records, 'records', unsent.records)),
      );
      expect((await c2.identity()).role, DeviceRole.client);

      // NOT LOST (app 1.4.3): its next connection hands in the rest, once,
      // whole — and from then on it is refused.
      final handIn = await sim.sync(c2);
      expect(handIn.refused, SyncRefusal.revoked);
      expect(handIn.handedIn, isTrue);
      expect((await SyncRepository(c2.db).pendingUploads()).isEmpty, isTrue);
      expect(await hub().query('invoices'), hasLength(8));
      for (final invoice in await hub().query('invoices')) {
        expect(
          await hub().query('invoice_items',
              where: 'invoice_id = ?', whereArgs: [invoice['id']]),
          hasLength(2),
        );
        expect(
          await hub().query('debt_transactions',
              where: 'invoice_id = ?', whereArgs: [invoice['id']]),
          hasLength(1),
        );
      }
      expect((await sim.sync(c2)).refused, SyncRefusal.revoked);
      expect(await hub().query('invoices'), hasLength(8));
      // Nothing is unsent: it leaves without a question, with its sales.
      await DeviceRepository(c2.db).leaveShop();
      expect((await c2.identity()).role, DeviceRole.standalone);
      expect(await c2.db.query('invoices'), hasLength(8));
      expect(await notes(c2.db, 'DEVICE_UNSENT_LOST'), isEmpty);

      // The other counter and the Hub agree about all of it.
      await settle([c3]);
      expect(await c3.db.query('invoices'), hasLength(8));
    });

    test('a device with nothing unsent leaves the shop without a question',
        () async {
      await sell(c2);
      await settle();
      await DeviceRepository(c2.db).leaveShop();
      expect((await c2.identity()).role, DeviceRole.standalone);
      expect(await notes(c2.db, 'DEVICE_UNSENT_LOST'), isEmpty);
    });

    test('tidying a client\'s log never drops unsent work, and a sale made '
        'and then changed is still known as one the Hub has not seen',
        () async {
      // (What joining wrote down is up first.)
      await settle();
      final sold = await sell(c2);
      await sell(c2);
      await c2.db.update('invoices', {'note': 'later'},
          where: 'id = ?', whereArgs: [sold['id']]);
      final sync = SyncRepository(c2.db);
      expect(await sync.changeCount(), 5);
      // No age and no size ever cuts a client's log.
      final removed = await sync.compact(
        now: DateTime.now().add(const Duration(days: 4000)),
        keepFor: Duration.zero,
        maxLines: 1,
      );
      expect(removed, 1, reason: 'only the two lines of one row became one');
      expect(await sync.changeCount(), 4);
      expect((await sync.pendingUploads()).records, 2);
      expect(await sync.floor(), 0);
      expect(await SyncOutbox.isPrivate(c2.db, 'invoices', sold['uuid']), isTrue);

      await settle();
      expect((await byUuid(hub(), 'invoices', sold['uuid']))!['note'], 'later');
      expect(await sync.changeCount(), 0,
          reason: 'acknowledged lines are gone');
      expect(await c2.db.query('deleted_rows'), isEmpty);
    });

    test('a sale made while the connection is open goes up without anybody '
        'asking, and what the Hub then changes comes down', () async {
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final hubSession = HubSession(
        db: hub(),
        link: hubEnd,
        host: sim.host,
        peerDeviceNo: 1,
      );
      final serving = hubSession.run();
      var caughtUp = 0;
      final running = ClientSession(
        db: c2.db,
        link: clientEnd,
        appVersion: Sim.appVersion,
        outboxPoll: const Duration(milliseconds: 20),
        events: ClientEvents(onCaughtUp: (_) => caughtUp++),
      ).run();

      Future<void> until(Future<bool> Function() done, String what) async {
        for (var i = 0; i < 400; i++) {
          if (await done()) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('never: $what');
      }

      await until(() async => caughtUp > 0, 'caught up');
      expect(await SyncRepository(c2.db).hubReachable(), isTrue);
      // The cashier sells: nothing is asked of the network, and a moment
      // later the sale is on the Hub.
      final sold = await sell(c2);
      await until(
        () async => await byUuid(hub(), 'invoices', sold['uuid']) != null,
        'the sale on the Hub',
      );
      await until(() async => await SyncOutbox(c2.db).isEmpty, 'acknowledged');
      // The Hub changes something and says so.
      await insertProduct(hub(), name: 'New on the Hub');
      await hubSession.notify(await SyncRepository(hub()).head());
      await until(
        () async => (await c2.db.query('products')).isNotEmpty,
        'the product on the counter',
      );
      clientEnd.cut();
      await running;
      await serving;
      // The line is gone, and the device says so at once.
      expect(await SyncRepository(c2.db).hubReachable(), isFalse);
    });
  });

  group('a long time away', () {
    test('six hundred sales made offline go up in batches of bounded size, '
        'each written by the Hub in one go — and the last batch is not '
        'slower than the first', () async {
      final tea = await insertProduct(hub(), name: 'Tea');
      final ahmad = await insertCustomer(hub());
      await settle();
      final teaHere = await idOn(c2.db, 'products', hub(), tea);
      final ahmadHere = await idOn(c2.db, 'customers', hub(), ahmad);
      for (var i = 0; i < 600; i++) {
        await sell(
          c2,
          product: teaHere,
          customer: i % 5 == 0 ? ahmadHere : null,
          lines: 2,
        );
      }
      c2.pushLimit = SyncOutbox.defaultLimit;
      final unsent = await SyncRepository(c2.db).pendingUploads();
      expect(unsent.records, 600 + 120);
      // A sale and its two lines; on credit, the customer written into the
      // sale afterwards (a second line of the log) and the ledger entry.
      expect(unsent.lines, 600 * 3 + 120 * 2);

      final times = <int>[];
      var most = 0;
      while (true) {
        final watch = Stopwatch()..start();
        final batch = await sim.nextBatch(c2);
        if (batch.rows.isEmpty) break;
        final result = await sim.deliver(c2, batch);
        expect(result.applied, isTrue);
        expect(result.waiting, 0);
        await SyncOutbox(c2.db)
            .acknowledge(result.to, head: batch.head, sent: batch);
        times.add(watch.elapsedMilliseconds);
        if (batch.rows.length > most) most = batch.rows.length;
      }
      expect(most, lessThanOrEqualTo(SyncOutbox.defaultLimit * 3));
      expect(times.length, inInclusiveRange(15, 30));
      final firstThird = times.take(times.length ~/ 3).reduce((a, b) => a + b);
      final lastThird = times
          .skip(times.length - times.length ~/ 3)
          .reduce((a, b) => a + b);
      // ignore: avoid_print
      print('upload of 1,920 rows: ${times.length} batches, '
          '${times.reduce((a, b) => a + b)} ms in all, first third '
          '$firstThird ms, last third $lastThird ms, largest batch $most rows');
      expect(lastThird, lessThan(firstThird * 3 + 500),
          reason: 'a batch costs what it holds, not what the log holds');
      expect(await hub().query('invoices'), hasLength(600));
      expect(await hub().query('invoice_items'), hasLength(1200));
      expect(await SyncOutbox(c2.db).isEmpty, isTrue);
      await settle();
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('two devices changed the same thing', () {
    late int tea;
    late int teaOn2;
    late int teaOn3;
    late Object? teaUuid;

    setUp(() async {
      tea = await insertProduct(hub(), name: 'Tea');
      await settle();
      teaOn2 = await idOn(c2.db, 'products', hub(), tea);
      teaOn3 = await idOn(c3.db, 'products', hub(), tea);
      teaUuid = (await hub().query('products')).single['uuid'];
    });

    Future<void> pause() =>
        Future<void>.delayed(const Duration(milliseconds: 15));

    test('different columns of one product: both changes stay, and nobody '
        'is told there was a conflict', () async {
      await c2.db.update('products', {'name': 'Green tea', 'name_norm': 'green tea'},
          where: 'id = ?', whereArgs: [teaOn2]);
      await c3.db.update('products', {'price_minor': 2500},
          where: 'id = ?', whereArgs: [teaOn3]);
      await hub().update('products', {'cost_minor': 400},
          where: 'id = ?', whereArgs: [tea]);
      await settle();
      final row = (await hub().query('products')).single;
      expect(row['name'], 'Green tea');
      expect(row['price_minor'], 2500);
      expect(row['cost_minor'], 400);
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await notes(db, 'SYNC_CONFLICT'), isEmpty);
      }
    });

    test('the same column: the later change wins on every device, and the '
        'audit log of the shop says which value lost — whoever was later',
        () async {
      // The counter first, the Hub after it: the Hub's stays.
      await c2.db.update('products', {'price_minor': 2000},
          where: 'id = ?', whereArgs: [teaOn2]);
      await pause();
      await hub().update('products', {'price_minor': 3000},
          where: 'id = ?', whereArgs: [tea]);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await byUuid(db, 'products', teaUuid))!['price_minor'], 3000);
      }
      var conflict = (await notes(hub(), 'SYNC_CONFLICT')).single;
      var details = conflict['details']! as Map;
      expect(details['names'], 'price_minor');
      expect(details['kept'], ['price_minor']);
      expect((details['lost']! as Map)['price_minor'], 2000);
      expect(details['device_name'], 'Counter 2');
      expect(conflict['product_id'], tea);
      // It travelled: the counters' audit logs have the line too.
      expect(await notes(c3.db, 'SYNC_CONFLICT'), hasLength(1));

      // The Hub first, the counter after it: the counter's replaces it.
      await hub().update('products', {'price_minor': 3500},
          where: 'id = ?', whereArgs: [tea]);
      await pause();
      await c3.db.update('products', {'price_minor': 4000},
          where: 'id = ?', whereArgs: [teaOn3]);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect((await byUuid(db, 'products', teaUuid))!['price_minor'], 4000);
      }
      conflict = (await notes(hub(), 'SYNC_CONFLICT')).last;
      details = conflict['details']! as Map;
      expect(details['replaced'], ['price_minor']);
      expect((details['lost']! as Map)['price_minor'], 3500);
      expect(details['device_name'], 'Counter 3');
    });

    test('two counters, both away: the one whose change is later wins, '
        'whoever connects first', () async {
      await c3.db.update('products', {'price_minor': 1111},
          where: 'id = ?', whereArgs: [teaOn3]);
      await pause();
      await c2.db.update('products', {'price_minor': 2222},
          where: 'id = ?', whereArgs: [teaOn2]);
      // The later one connects FIRST.
      expect((await sim.sync(c2)).caughtUp, isTrue);
      expect((await sim.sync(c3)).caughtUp, isTrue);
      await settle();
      expect((await hub().query('products')).single['price_minor'], 2222);
      expect(await notes(hub(), 'SYNC_CONFLICT'), hasLength(1));
    });

    test('a phone whose clock ran ahead does not win for hours: its stamp '
        'is taken as a moment from now, and a later change beats it',
        () async {
      // The phone's clock was moved three hours ahead after it last saw
      // the Hub: what it stamps is three hours in the future.
      await c2.db.update(
          'local_state', {'clock_offset_ms': const Duration(hours: 3).inMilliseconds});
      await c2.db.update('products', {'price_minor': 2000},
          where: 'id = ?', whereArgs: [teaOn2]);
      final stamped = (await c2.db.query('products')).single['updated_at']! as int;
      expect(stamped, greaterThan(now() + const Duration(hours: 2).inMilliseconds));
      // (The connection itself puts the phone's clock right again.)
      await settle();
      final kept = (await hub().query('products')).single;
      expect(kept['price_minor'], 2000);
      expect(
        kept['updated_at']! as int,
        lessThanOrEqualTo(now() + SyncReceiver.maxAhead.inMilliseconds),
        reason: 'the shop does not keep a stamp from the far future',
      );
      expect((await c2.db.query('products')).single['updated_at'],
          kept['updated_at'], reason: 'the phone has the shop\'s stamp');

      // Ten minutes later the other counter changes the price, having
      // seen nothing of this. It is later, and it wins.
      await c3.db.update('local_state',
          {'clock_offset_ms': const Duration(minutes: 10).inMilliseconds});
      await c3.db.update('products', {'price_minor': 2600},
          where: 'id = ?', whereArgs: [teaOn3]);
      final batch = await sim.nextBatch(c3);
      final result = await SyncReceiver(
        hub(),
        now: () => DateTime.now().add(const Duration(minutes: 10)),
      ).receive(2, batch);
      expect(result.applied, isTrue);
      expect((await hub().query('products')).single['price_minor'], 2600);
    });

    test('a barcode two devices gave to two products: the first to reach '
        'the Hub keeps it, the other product comes in without it — on every '
        'device — and the audit log says so', () async {
      final mine = await c2.db.insert('products', {
        'name': 'Counter\'s biscuit',
        'name_norm': 'counter\'s biscuit',
        'barcode': '6280001',
        'code': 'B1',
        'kind': 'GOODS',
        'price_minor': 500,
        'currency_code': 'SYP',
        'created_at': now(),
        'updated_at': now(),
      });
      final mineUuid = (await c2.db.query('products',
              where: 'id = ?', whereArgs: [mine]))
          .single['uuid'];
      await hub().insert('products', {
        'name': 'Hub\'s biscuit',
        'name_norm': 'hub\'s biscuit',
        'barcode': '6280001',
        'code': 'B1',
        'kind': 'GOODS',
        'price_minor': 550,
        'currency_code': 'SYP',
        'created_at': now(),
        'updated_at': now(),
      });
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final holder =
            (await db.query('products', where: "barcode = '6280001'")).single;
        expect(holder['name'], 'Hub\'s biscuit');
        final other = (await byUuid(db, 'products', mineUuid))!;
        expect(other['name'], 'Counter\'s biscuit');
        expect(other['barcode'], isNull);
        expect(other['code'], isNull);
        expect(other['price_minor'], 500);
      }
      final said = await notes(hub(), 'SYNC_DUPLICATE');
      expect(
        {for (final note in said) (note['details']! as Map)['names']},
        {'barcode: 6280001', 'code: B1'},
      );
      expect(said.first['product_name'], 'Counter\'s biscuit');
    });

    test('the same package and the same level price made on two devices '
        'are one row everywhere, and what points at the counter\'s row '
        'points at the shop\'s', () async {
      final unit = await insertUnit(hub());
      await settle();
      Future<int> package(Database db, int product, int unitId, int price) =>
          db.insert('product_packages', {
            'product_id': product,
            'unit_id': unitId,
            'factor_thousandths': 12000,
            'price_minor': price,
            'round_price': 0,
            'sort_order': 0,
            'created_at': now(),
          });
      await package(hub(), tea, unit, 11000);
      await hub().insert('product_level_prices',
          {'product_id': tea, 'level_id': 2, 'price_minor': 900});
      await pause();
      final box = await package(
          c2.db, teaOn2, await idOn(c2.db, 'units', hub(), unit), 12000);
      await c2.db.insert('product_level_prices',
          {'product_id': teaOn2, 'level_id': 2, 'price_minor': 950});
      // The counter sells its own box before it has heard of the Hub's.
      final sold = await sell(c2, product: teaOn2);
      await c2.db.update('invoice_items', {'package_id': box},
          where: 'invoice_id = ?', whereArgs: [sold['id']]);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final packages = await db.query('product_packages');
        expect(packages, hasLength(1));
        // The counter's was later.
        expect(packages.single['price_minor'], 12000);
        final prices = await db.query('product_level_prices');
        expect(prices, hasLength(1));
        expect(prices.single['price_minor'], 950);
        final item = (await db.query('invoice_items')).single;
        expect(item['package_id'], packages.single['id']);
      }
    });
  });

  group('deleting', () {
    test('an expense and an unused product deleted on a counter are gone '
        'everywhere; a product the shop has sold meanwhile is switched off '
        'instead and comes back to the counter', () async {
      final rent = await hub()
          .insert('expense_categories', {'name': 'Rent', 'created_at': now()});
      final spare = await insertProduct(hub(), name: 'Spare');
      final sugar = await insertProduct(hub(), name: 'Sugar');
      final expense = await hub().insert('expenses', {
        'category_id': rent,
        'amount_minor': 300,
        'currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'amount_base_minor': 300,
        'spent_at': now(),
        'created_at': now(),
        'updated_at': now(),
      });
      await hub().insert('product_level_prices',
          {'product_id': spare, 'level_id': 2, 'price_minor': 900});
      await settle();

      await c2.db.delete('expenses',
          where: 'id = ?',
          whereArgs: [await idOn(c2.db, 'expenses', hub(), expense)]);
      await c2.db.delete('products',
          where: 'id = ?',
          whereArgs: [await idOn(c2.db, 'products', hub(), spare)]);
      // Sugar: unused as far as the counter knows — but the Hub sells it.
      final sugarUuid = (await hub().query('products',
              where: 'id = ?', whereArgs: [sugar]))
          .single['uuid'];
      await c2.db.delete('products',
          where: 'id = ?',
          whereArgs: [await idOn(c2.db, 'products', hub(), sugar)]);
      final invoice = await insertInvoice(hub(), invoiceNo: 1);
      await insertInvoiceItem(hub(), invoiceId: invoice, productId: sugar);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await db.query('expenses'), isEmpty);
        expect(await db.query('product_level_prices'), isEmpty);
        final products = await db.query('products');
        expect(products.single['name'], 'Sugar');
        expect(products.single['is_active'], 0);
        expect(products.single['uuid'], sugarUuid);
        expect((await db.query('invoice_items')).single['product_id'],
            products.single['id']);
      }
    });

    test('a product a counter deleted and the shop keeps comes back WHOLE: '
        'its package and that package\'s prices, its level price, the '
        'special price a customer has for it and the audit lines that name '
        'it — everything the delete had taken along or emptied on that '
        'counter — and what the shop adds to it afterwards arrives too',
        () async {
      // (Chaos seeds 1036, 1049 and 1055: the product came back alone.)
      final unit = await insertUnit(hub());
      final rice = await insertProduct(hub(), name: 'Rice');
      final box = await hub().insert('product_packages', {
        'product_id': rice,
        'unit_id': unit,
        'factor_thousandths': 12000,
        'price_minor': 11000,
        'round_price': 0,
        'sort_order': 0,
        'created_at': now(),
      });
      await hub().insert('product_level_prices',
          {'product_id': rice, 'level_id': 2, 'price_minor': 900});
      await hub().insert('package_level_prices',
          {'package_id': box, 'level_id': 2, 'price_minor': 10000});
      final ahmad = await insertCustomer(hub());
      await hub().insert('customer_prices', {
        'customer_id': ahmad,
        'product_id': rice,
        'package_id': box,
        'price_minor': 9500,
        'updated_at': now(),
      });
      await hub().insert('audit_log', {
        'created_at': now(),
        'action': 'PRICE_CHANGE',
        'entity_type': 'product',
        'entity_id': rice,
        'product_id': rice,
      });
      await settle();

      // The counter deletes it: unused, as far as it knows.
      final riceOn2 = await idOn(c2.db, 'products', hub(), rice);
      await c2.db.delete('products', where: 'id = ?', whereArgs: [riceOn2]);
      expect(await c2.db.query('product_packages'), isEmpty);
      expect(await c2.db.query('customer_prices'), isEmpty);
      final emptied = (await c2.db.query('audit_log',
              where: "action = 'PRICE_CHANGE'"))
          .single;
      expect(emptied['product_id'], isNull);
      // Meanwhile the shop sold it — it stays, switched off.
      final invoice = await insertInvoice(hub(), invoiceNo: 1);
      await insertInvoiceItem(hub(), invoiceId: invoice, productId: rice);

      // `settle` compares every table of every device with the Hub's.
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        final product = (await db.query('products')).single;
        expect(product['is_active'], 0);
        final package = (await db.query('product_packages')).single;
        expect(package['product_id'], product['id']);
        expect((await db.query('package_level_prices')).single['package_id'],
            package['id']);
        expect((await db.query('product_level_prices')).single['product_id'],
            product['id']);
        final special = (await db.query('customer_prices')).single;
        expect(special['product_id'], product['id']);
        expect(special['package_id'], package['id']);
        final line = (await db.query('audit_log',
                where: "action = 'PRICE_CHANGE'"))
            .single;
        expect(line['product_id'], product['id']);
        expect(line['entity_id'], product['id']);
      }

      // And the shop goes on with it: a price for the package that came
      // back finds its package on the counter.
      await hub().insert('package_level_prices',
          {'package_id': box, 'level_id': 3, 'price_minor': 9000});
      await settle();
      expect(await c2.db.query('package_level_prices'), hasLength(2));
    });

    test('the Hub deleted a product while a counter was selling it: the '
        'sale arrives, its line without the product (as on every device), '
        'and a price the counter set for it is dropped — with a line in '
        'the audit log', () async {
      final gone = await insertProduct(hub(), name: 'Old stock');
      await settle();
      final goneHere = await idOn(c2.db, 'products', hub(), gone);
      final sold = await sell(c2, product: goneHere, total: 4000);
      await c2.db.insert('product_level_prices',
          {'product_id': goneHere, 'level_id': 3, 'price_minor': 700});
      await hub().delete('products', where: 'id = ?', whereArgs: [gone]);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await db.query('products'), isEmpty);
        expect(await db.query('product_level_prices'), isEmpty);
        final invoice = (await byUuid(db, 'invoices', sold['uuid']))!;
        expect(invoice['total_minor'], 4000);
        final item = (await db.query('invoice_items')).single;
        expect(item['product_id'], isNull);
        expect(item['product_name'], 'Sugar');
      }
      final dropped = (await notes(hub(), 'SYNC_DROPPED')).single;
      expect((dropped['details']! as Map)['table'], 'product_level_prices');
      expect(((dropped['details']! as Map)['row']! as Map)['price_minor'], 700);
    });

    test('the Hub deleted a product a counter goes on changing, and the '
        'counter does not hear of it for a long time — its connections end '
        'before the news, the Hub tidies its log meanwhile: the delete '
        'still stands, the product does not come back without its parts',
        () async {
      // (Chaos seed 2034: the tombstone was dropped by its age although
      // the delete had been said again; the counter's next upload of the
      // product was taken as a new product — on every device, with its
      // package only on the counter that never lost it.)
      final unit = await insertUnit(hub());
      final rice = await insertProduct(hub(), name: 'Rice');
      await hub().insert('product_packages', {
        'product_id': rice,
        'unit_id': unit,
        'factor_thousandths': 12000,
        'price_minor': 11000,
        'round_price': 0,
        'sort_order': 0,
        'created_at': now(),
      });
      await settle();
      final here = await idOn(c2.db, 'products', hub(), rice);
      Future<void> rename(String name) => c2.db.update(
            'products',
            {'name': name},
            where: 'id = ?',
            whereArgs: [here],
          );

      await rename('Rice 1');
      await hub().delete('products', where: 'id = ?', whereArgs: [rice]);
      for (final name in ['Tea', 'Salt', 'Oil']) {
        await insertProduct(hub(), name: name);
      }
      await settle([c3]);
      // Counter 2's upload arrives — the Hub says the delete again, AFTER
      // the three new products in its log — and the connection ends when
      // the counter has taken the first two of them: it has pulled past
      // the first word of the delete without ever reading a delete.
      c2.batchLimit = 2;
      var answers = 0;
      await sim.sync(
        c2,
        cutHubBefore: (m) => m.type == SyncMessageType.rows && ++answers > 1,
      );
      expect(await c2.db.query('products'), hasLength(3),
          reason: 'Rice and two of the new ones: it has not heard yet');
      // The Hub tidies its log: the first word of the delete goes with
      // everything every device has pulled.
      await SyncRepository(hub()).compact();
      // The counter changes the product again, and connects for good.
      await rename('Rice 2');
      c2.batchLimit = 7;

      await settle();
      for (final device in [sim.hub, c2, c3]) {
        expect(
          [for (final row in await device.db.query('products')) row['name']]
            ..sort(),
          ['Oil', 'Salt', 'Tea'],
          reason: '${device.name}: what the Hub deleted is not made anew by '
              'a late change',
        );
        expect(await device.db.query('product_packages'), isEmpty,
            reason: device.name);
      }
      // Once everybody knows, the tombstone has done its work.
      await SyncRepository(hub()).compact();
      expect(await hub().query('deleted_rows'), isEmpty);
    });
  });

  group('money owed', () {
    test('two counters sell on credit to the same customer while neither '
        'sees the other: both sales stand, the balance is the same on '
        'every device, and the audit log says the limit was passed',
        () async {
      final ahmad = await insertCustomer(hub());
      await hub().update('customers', {'credit_limit_base_minor': 1000},
          where: 'id = ?', whereArgs: [ahmad]);
      await settle();
      final uuid = (await hub().query('customers')).single['uuid'];
      await sell(c2,
          customer: await idOn(c2.db, 'customers', hub(), ahmad), total: 700);
      await sell(c3,
          customer: await idOn(c3.db, 'customers', hub(), ahmad), total: 700);
      // Each is within the limit as far as it can know.
      expect(await balance(c2.db, uuid), 700);
      expect(await balance(c3.db, uuid), 700);

      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db, uuid), 1400);
        expect(await db.query('invoices'), hasLength(2));
      }
      final over = (await notes(hub(), 'SYNC_OVER_LIMIT')).single;
      final details = over['details']! as Map;
      expect(details['customer'], 'Ahmad');
      expect(details['new_balance'], 1400);
      expect(details['limit'], 1000);
      expect(over['entity_type'], 'customer');
      expect(over['entity_id'], ahmad);
    });

    test('payments taken on two counters and on the Hub: every receipt has '
        'a number of its own device, and the balance adds up everywhere',
        () async {
      final ahmad = await insertCustomer(hub());
      await settle();
      final uuid = (await hub().query('customers')).single['uuid'];
      await sell(c2,
          customer: await idOn(c2.db, 'customers', hub(), ahmad), total: 9000);
      Future<void> pay(Database db, int amount) async {
        await DebtRepository(db).recordPayment(
          customerId: (await byUuid(db, 'customers', uuid))!['id']! as int,
          amountMinor: amount,
          currencyCode: 'SYP',
          currencyDecimals: 0,
          baseCode: 'SYP',
          baseDecimals: 0,
        );
      }

      await pay(c2.db, 1000);
      await pay(c3.db, 2000);
      await pay(hub(), 500);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db, uuid), 5500);
        final receipts = [
          for (final row in await db.query('debt_transactions',
              where: 'receipt_no IS NOT NULL'))
            (row['receipt_no']! as int) ~/ SyncSchema.numberSpan,
        ]..sort();
        expect(receipts, [0, 1, 2]);
      }
    });
  });

  group('correcting what the Hub already has (Q4)', () {
    test('a sale the Hub has not seen is corrected freely, offline; one '
        'that reached the Hub — its own or, since app 1.4.3, another '
        'device\'s — only with the Hub\'s yes, asked for over the '
        'connection', () async {
      final corrections = InvoiceCorrectionRepository(c2.db);
      final private = await sell(c2);
      expect(await corrections.clientRefusal(private['id']! as int), isNull);

      final sent = await sell(c2);
      final theirs = await insertInvoice(hub(), invoiceNo: 5);
      await insertInvoiceItem(hub(), invoiceId: theirs);
      await settle();
      // `private` went up with the same connection: both have reached the
      // Hub, and the connection is closed now.
      expect(await SyncRepository(c2.db).hubReachable(), isFalse);
      expect(await corrections.clientRefusal(sent['id']! as int),
          HubOnlyReason.needsHub);
      await expectLater(
        corrections.voidInvoice(sent['id']! as int, reason: 'x'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub)),
      );
      expect((await byUuid(c2.db, 'invoices', sent['uuid']))!['voided_at'],
          isNull);

      // The Hub is there (the connection writes this down while it lives):
      // the screen goes on and ASKS — the void itself takes nothing but
      // the Hub's yes (app 1.4.3: another device may be at the same sale).
      await SyncStore(c2.db).write(SyncStore.hubLiveAt, now());
      expect(await corrections.clientRefusal(sent['id']! as int), isNull);
      await expectLater(
        corrections.voidInvoice(sent['id']! as int, reason: 'x'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub)),
      );
      // Asked over the connection, as `ClientRuntime.claim` does: yes.
      final uuid = SyncSchema.uuidText(sent['uuid']);
      expect(await corrections.needsClaim(sent['id']! as int), uuid);
      final answer = await sim.ask(
        c2,
        'claim',
        {'kind': CorrectionClaims.invoice, 'uuid': uuid},
        true,
      );
      expect(answer, containsPair('ok', 1));
      await CorrectionClaims.take(c2.db, CorrectionClaims.invoice, uuid);
      await corrections.voidInvoice(sent['id']! as int, reason: 'wrong price');
      // Another device's sale is corrected the same way — it was the main
      // device's alone before 1.4.3.
      final theirsHere = await idOn(c2.db, 'invoices', hub(), theirs);
      expect(await corrections.needsClaim(theirsHere), isNotNull);
      expect(await corrections.clientRefusal(theirsHere),
          HubOnlyReason.needsHub);

      await settle();
      for (final db in [hub(), c3.db]) {
        expect((await byUuid(db, 'invoices', sent['uuid']))!['voided_at'],
            isNotNull);
      }
    });

    test('a payment the Hub has is taken back only with the Hub there — '
        'and, since app 1.4.2, with its yes; one it has not seen, at once',
        () async {
      final ahmad = await insertCustomer(hub());
      await settle();
      final here = await idOn(c2.db, 'customers', hub(), ahmad);
      final debts = DebtRepository(c2.db);
      Future<DebtEntry> pay() => debts.recordPayment(
            customerId: here,
            amountMinor: 1000,
            currencyCode: 'SYP',
            currencyDecimals: 0,
            baseCode: 'SYP',
            baseDecimals: 0,
          );
      final sent = await pay();
      await settle();
      final fresh = await pay();
      // Offline: the fresh one is this device's alone.
      await debts.reverse(fresh.id, reason: 'typed twice');
      await expectLater(
        debts.reverse(sent.id, reason: 'x'),
        throwsA(isA<HubOnlyException>()
            .having((e) => e.reason, 'reason', HubOnlyReason.needsHub)),
      );
      // The Hub is there, and has not been asked: still no (app 1.4.2 —
      // another device may be cancelling the same entry right now).
      await SyncStore(c2.db).write(SyncStore.hubLiveAt, now());
      await expectLater(
        debts.reverse(sent.id, reason: 'x'),
        throwsA(isA<HubOnlyException>()),
      );
      // Asked over the connection, as `ClientRuntime.claim` does: yes.
      final entry = SyncSchema.uuidText(
        (await c2.db.query(
          'debt_transactions',
          columns: ['uuid'],
          where: 'id = ?',
          whereArgs: [sent.id],
        ))
            .single['uuid'],
      );
      final answer = await sim.ask(
        c2,
        'claim',
        {'kind': CorrectionClaims.debt, 'uuid': entry},
        true,
      );
      expect(answer, containsPair('ok', 1));
      await CorrectionClaims.take(c2.db, CorrectionClaims.debt, entry);
      await SyncStore(c2.db).write(SyncStore.hubLiveAt, now());
      await debts.reverse(sent.id, reason: 'wrong customer');
      await settle();
      final uuid = (await hub().query('customers')).single['uuid'];
      for (final db in [hub(), c2.db, c3.db]) {
        expect(await balance(db, uuid), 0);
        expect(await db.query('debt_transactions'), hasLength(4));
      }
    });
  });

  group('what comes down while something waits to go up', () {
    test('the Hub\'s rows do not overwrite what this device changed and '
        'has not sent: its columns stay, the others are the Hub\'s — and '
        'when both changed the same one, this device\'s audit log says so',
        () async {
      final tea = await insertProduct(hub(), name: 'Tea');
      await settle();
      final here = await idOn(c2.db, 'products', hub(), tea);
      await c2.db.update('products', {'name': 'Green tea'},
          where: 'id = ?', whereArgs: [here]);
      await hub().update('products', {'price_minor': 2500, 'cost_minor': 100},
          where: 'id = ?', whereArgs: [tea]);

      Future<ApplyResult> pullOnly() async => SyncApplier(c2.db).apply(
            SyncBatch.fromJson(
              (jsonDecode(jsonEncode((await SyncReader(hub()).read(
                after: await c2.cursor(),
                forDevice: 1,
              ))
                      .toJson())) as Map)
                  .cast<String, Object?>(),
            ),
          );

      expect((await pullOnly()).changed, 1);
      var row = (await c2.db.query('products')).single;
      expect(row['name'], 'Green tea', reason: 'unsent: stays');
      expect(row['price_minor'], 2500);
      expect(row['cost_minor'], 100);
      expect((await SyncRepository(c2.db).pendingUploads()).records, 1);
      expect(await notes(c2.db, 'SYNC_CONFLICT'), isEmpty);

      // Now both change the price.
      await c2.db.update('products', {'price_minor': 2700},
          where: 'id = ?', whereArgs: [here]);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      await hub().update('products', {'price_minor': 2900},
          where: 'id = ?', whereArgs: [tea]);
      await pullOnly();
      row = (await c2.db.query('products')).single;
      expect(row['price_minor'], 2900,
          reason: 'the later change wins, wherever the two meet');
      expect(row['name'], 'Green tea');
      var said = (await notes(c2.db, 'SYNC_CONFLICT')).single;
      var details = said['details']! as Map;
      expect(details['names'], 'price_minor');
      expect(details['here'], 1);
      expect(details['replaced'], ['price_minor']);
      expect(details['lost'], {'price_minor': 2700});
      // The price is no longer something this device has to send; the name
      // still is.
      expect((await SyncRepository(c2.db).pendingUploads()).records, 1);

      // The other way round: the Hub first, this device later — its change
      // stays, goes up, and the note says what it replaces.
      await hub().update('products', {'cost_minor': 300},
          where: 'id = ?', whereArgs: [tea]);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      await c2.db.update('products', {'cost_minor': 350},
          where: 'id = ?', whereArgs: [here]);
      await pullOnly();
      row = (await c2.db.query('products')).single;
      expect(row['cost_minor'], 350);
      said = (await notes(c2.db, 'SYNC_CONFLICT')).last;
      details = said['details']! as Map;
      expect(details['names'], 'cost_minor');
      expect(details['kept'], ['cost_minor']);
      expect(details['lost'], {'cost_minor': 300});

      // Then it all goes up, and every device holds the same.
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        row = (await db.query('products')).single;
        expect(row['name'], 'Green tea');
        expect(row['price_minor'], 2900);
        expect(row['cost_minor'], 350);
      }
    });

    test('the number prefix of a device is known to everybody: it asks the '
        'Hub for it (app 1.4.2 — on its own it changes nothing), and the '
        'Hub tells every device; a paper that carries no prefix of its own '
        'is shown with the right one on every device', () async {
      await expectLater(
        SyncRepository(c2.db).setNumberPrefix('K'),
        throwsA(isA<PrefixNeedsHubException>()),
      );
      final granted = await sim.ask(c2, 'prefix', {'prefix': 'K'});
      expect(granted, containsPair('ok', 1));
      await SyncRepository(c2.db)
          .setNumberPrefix(granted!['prefix']! as String, granted: true);
      await settle();
      for (final db in [hub(), c2.db, c3.db]) {
        expect(
          (await db.query('devices', where: 'device_no = 1')).single['prefix'],
          'K',
        );
      }

      // The main device's own prefix: its row in the list is its own to
      // write, and says so at once — the others hear of it like of any row.
      await SyncRepository(hub()).setNumberPrefix('m');
      expect(
        (await hub().query('devices', where: 'is_hub = 1')).single['prefix'],
        'M',
      );
      await settle();
      for (final db in [c2.db, c3.db]) {
        expect(
          (await db.query('devices', where: 'device_no = 0')).single['prefix'],
          'M',
        );
      }

      // "B-17" is one paper: every device knows which prefixes the others
      // use (its own is not among them), a removed device's included.
      final third =
          (await c3.db.query('devices', where: 'device_no = 2')).single;
      expect(third['prefix'], isNot(anyOf('', 'K', 'M')));
      expect(await SyncRepository(hub()).prefixesOfOthers(),
          {'K', third['prefix']});
      expect(await SyncRepository(c2.db).prefixesOfOthers(),
          {'M', third['prefix']});
      expect(await SyncRepository(c3.db).prefixesOfOthers(), {'M', 'K'});
      await DeviceRepository(hub()).revoke(1);
      expect(await SyncRepository(hub()).prefixesOfOthers(),
          {'K', third['prefix']});
    });

    test('a device is not sent back what it sent itself — and gets a row '
        'again the moment somebody else has touched it', () async {
      final sold = await sell(c2);
      await sim.sync(c2);
      final after = await c2.cursor();
      final hubNo = SyncSchema.tableNo['invoices'];
      bool has(SyncBatch batch) => batch.rows.any((row) =>
          SyncSchema.tableNo[row.table] == hubNo &&
          SyncSchema.uuidText(row.uuid) == SyncSchema.uuidText(sold['uuid']));
      // From the start of the log: its own lines are skipped for it, sent
      // to anybody else.
      expect(has(await SyncReader(hub()).read(after: 0, forDevice: 1)), isFalse);
      expect(has(await SyncReader(hub()).read(after: 0, forDevice: 2)), isTrue);
      // The Hub's owner voids the sale: now it travels to its maker too.
      await hub().update('invoices', {'voided_at': now(), 'void_reason': 'x'},
          where: 'uuid = ?', whereArgs: [sold['uuid']]);
      final batch = await SyncReader(hub()).read(after: after, forDevice: 1);
      expect(has(batch), isTrue);
      await settle();
      expect((await byUuid(c2.db, 'invoices', sold['uuid']))!['voided_at'],
          isNotNull);
    });
  });
}
