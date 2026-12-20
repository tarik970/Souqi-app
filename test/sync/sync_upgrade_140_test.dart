import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// A CLIENT THAT SOLD ON APP 1.4.0+8 IS UPDATED TO 1.4.1: THE SALES IT MADE
/// THERE GO UP TO THE HUB.
///
/// `test/fixtures/sync_1_4_0/` holds two database files written BY APP
/// 1.4.0+8 ITSELF (its own code, run from the commit of that version — see
/// `README.md` there for how): the Hub of a shop and one of its clients. On
/// 1.4.0 a client kept its sales to itself; this one made seven while the
/// Hub was away — one voided afterwards, one given a note, and its log
/// tidied in between, which on 1.4.0 turned the "made" lines of those two
/// into "changed" lines — and the Hub went on working meanwhile.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimDevice client;

  setUp(() async {
    final dir = Directory('test/fixtures/sync_1_4_0');
    sim = await Sim.adopt(
      hub: File('${dir.path}/hub.db'),
      clients: {'Counter 2': File('${dir.path}/client.db')},
    );
    client = sim.clients.single;
  });
  tearDown(() => sim.close());

  Future<List<Map<String, Object?>>> ownSales() => client.db.query(
        'invoices',
        where: 'invoice_no >= ?',
        whereArgs: [SyncSchema.numberSpan],
        orderBy: 'invoice_no',
      );

  test('the fixture is what 1.4.0+8 left: schema 14, a client with seven '
      'sales of its own that the Hub has never seen, held to 1.4.0\'s '
      'rules', () async {
    // (Opened by today's app: its database has been brought up to date.)
    expect(AppDatabase.schemaVersion, greaterThanOrEqualTo(14));
    expect((await client.identity()).role, DeviceRole.client);
    expect((await sim.hub.identity()).role, DeviceRole.hub);
    final sales = await ownSales();
    expect(
      [for (final row in sales) row['invoice_no']],
      [for (var i = 1; i <= 7; i++) SyncSchema.numberSpan + i],
    );
    expect(await sim.hub.db.query('invoices'), hasLength(2));
    // 1.4.0's rules: the ledger is the Hub's.
    final state = (await client.db.query('local_state')).single;
    expect(state['ro_mask'], isNot(SyncSchema.clientReadOnlyMask));
    expect(await SyncStore(client.db).read(SyncStore.rulesVersion), isNull);
    // Tidied on 1.4.0: the voided sale's line says "changed", not "made".
    final voided = sales.first;
    expect(voided['voided_at'], isNotNull);
    final lines = await client.db.query('change_log',
        where: 'tbl = ? AND row_uuid = ?',
        whereArgs: [SyncSchema.tableNo['invoices'], voided['uuid']]);
    expect(lines.single['op'], SyncSchema.opUpdate);
    expect(lines.single['cols'], isNull);
  });

  test('started on 1.4.1 the client takes on the new rules once, knows '
      'every sale it made as its own unsent work, and uploads all of it: '
      'the Hub has each sale with its number, its lines, the void and the '
      'note — and the client catches up with what the Hub did meanwhile',
      () async {
    // The app starts (what `AppStart.load` does).
    await client.restart();
    final state = (await client.db.query('local_state')).single;
    expect(state['ro_mask'], SyncSchema.clientReadOnlyMask);
    expect(await SyncStore(client.db).readInt(SyncStore.rulesVersion),
        SyncRepository.clientRules);
    final sales = await ownSales();
    for (final sale in sales) {
      expect(await SyncOutbox.isPrivate(client.db, 'invoices', sale['uuid']),
          isTrue, reason: '${sale['invoice_no']} is still only here');
    }
    final unsent = await SyncRepository(client.db).pendingUploads();
    expect(unsent.records, 7);
    // A second start changes nothing.
    final before = await client.db.query('change_log', orderBy: 'seq');
    await client.restart();
    expect(await client.db.query('change_log', orderBy: 'seq'), before);

    final result = await sim.sync(client);
    expect(result.refused, isNull);
    expect(result.caughtUp, isTrue);
    expect(result.stuck, isEmpty);

    final hub = sim.hub.db;
    expect(await hub.query('invoices'), hasLength(9));
    for (final sale in sales) {
      final onHub = (await hub.query('invoices',
              where: 'uuid = ?', whereArgs: [sale['uuid']]))
          .single;
      for (final column in const [
        'invoice_no',
        'series_no',
        'series_prefix',
        'total_minor',
        'total_base_minor',
        'created_at',
        'voided_at',
        'void_reason',
        'note',
      ]) {
        expect(onHub[column], sale[column],
            reason: '${sale['invoice_no']}.$column');
      }
      final here = await client.db.query('invoice_items',
          where: 'invoice_id = ?', whereArgs: [sale['id']]);
      final there = await hub.query('invoice_items',
          where: 'invoice_id = ?', whereArgs: [onHub['id']]);
      expect(there, hasLength(here.length), reason: '${sale['invoice_no']}');
    }
    expect(
      (await hub.rawQuery(
        'SELECT COUNT(*) AS n FROM invoice_items t JOIN invoices i '
        'ON i.id = t.invoice_id WHERE i.invoice_no >= ?',
        [SyncSchema.numberSpan],
      ))
          .first['n'],
      10,
    );
    // A line sold with one of the shop's products points at the Hub's row.
    final tea = (await hub.query('products', where: "name = 'Tea'")).single;
    final firstOnHub = (await hub.query('invoices',
            where: 'invoice_no = ?', whereArgs: [SyncSchema.numberSpan + 1]))
        .single;
    expect(
      (await hub.query('invoice_items',
              where: 'invoice_id = ?', whereArgs: [firstOnHub['id']]))
          .single['product_id'],
      tea['id'],
    );
    expect(
      await hub.query('audit_log', where: "action = 'INVOICE_VOID'"),
      hasLength(1),
    );

    // Down: what the Hub did while the counter was on its own.
    expect(
      (await client.db.query('products', where: "name = 'Sugar'"))
          .single['price_minor'],
      1750,
    );
    expect(await client.db.query('invoices'), hasLength(9));
    expect(await SyncOutbox(client.db).isEmpty, isTrue);

    // The same shop on both, row for row.
    final shop = await shopRows(sim.hub);
    final mine = await shopRows(client);
    for (final table in SyncSchema.tables) {
      expect(mine[table]!.keys.toSet(), shop[table]!.keys.toSet(),
          reason: '$table: the same rows');
      for (final MapEntry(key: uuid, value: row) in shop[table]!.entries) {
        expect(mine[table]![uuid], row, reason: '$table $uuid');
      }
    }
  });

  test('after the update the counter goes on where it was: the next sale '
      'has the next number, and it may take a payment — which 1.4.0 '
      'refused — that reaches the Hub', () async {
    final customer = (await client.db.query('customers')).single['id']! as int;
    // On 1.4.0's rules the database itself says no.
    await expectLater(
      DebtRepository(client.db).recordPayment(
        customerId: customer,
        amountMinor: 500,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      ),
      throwsA(isA<DatabaseException>().having(
          (e) => '$e', 'message', contains(SyncSchema.hubOnlyError))),
    );
    await client.restart();
    final payment = await DebtRepository(client.db).recordPayment(
      customerId: customer,
      amountMinor: 500,
      currencyCode: 'SYP',
      currencyDecimals: 0,
      baseCode: 'SYP',
      baseDecimals: 0,
    );
    expect(payment.receiptNo! ~/ SyncSchema.numberSpan, 1);
    await client.db.transaction((txn) async {
      await txn.rawUpdate(
          "UPDATE counters SET value = value + 1 WHERE name = 'invoice_no'");
    });
    expect(
      (await client.db.query('counters', where: "name = 'invoice_no'"))
          .single['value'],
      SyncSchema.numberSpan + 8,
    );
    expect((await sim.sync(client)).caughtUp, isTrue);
    expect(
      (await sim.hub.db.query('debt_transactions')).single['receipt_no'],
      payment.receiptNo,
    );
  });

  test('a client still on 1.4.0 that calls a 1.4.1 Hub is told to update '
      '— and loses nothing: its sales wait on it until it has', () async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final serving = HubSession(
      db: sim.hub.db,
      link: hubEnd,
      host: sim.host,
      peerDeviceNo: 1,
    ).run();
    final identity = await client.identity();
    // What app 1.4.0 says.
    await clientEnd.send(
      SyncMessage.json(SyncMessageType.hello, {
        'v': 1,
        'shop': SyncSchema.uuidText(identity.shopId),
        'no': identity.deviceNo,
        'install': identity.deviceId,
        'name': identity.deviceName,
        'app': '1.4.0+8',
        'schema': 14,
        'cursor': await client.cursor(),
      }),
    );
    SyncRefusal? refusal;
    await for (final message in clientEnd.messages) {
      if (message.type == SyncMessageType.refused) {
        refusal = SyncRefusal.parse(message.json['reason']);
      }
      break;
    }
    clientEnd.cut();
    await serving;
    expect(refusal, SyncRefusal.version);
    expect(await sim.hub.db.query('invoices'), hasLength(2));
    expect(await ownSales(), hasLength(7));
  });
}
