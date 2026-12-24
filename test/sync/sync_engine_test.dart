import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/shop_copy.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart' show AuditAction;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'shop_ops.dart';
import 'simulator.dart';

/// THE SYNC ENGINE AGAINST THE SIMULATOR (app 1.4a: the Hub's rows go down
/// to the clients; a client's own sales stay on it). No network: the app's
/// own sessions over links in memory, between real database files.
///
/// INVARIANT 1 — CONVERGENCE: a client that has pulled everything holds
/// exactly the shop the Hub holds, row for row, column for column.
/// INVARIANT 7 — IDEMPOTENCY: applying what was already applied changes
/// nothing, wherever a connection was cut.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;

  setUp(() async => sim = await Sim.open());
  tearDown(() => sim.close());

  /// Invariant 1 for [client]. What the client MADE and has not sent yet
  /// (the line that says it joined, until its first connection) is still
  /// its own: the Hub cannot have it.
  Future<void> expectConverged(SimDevice client, {String? reason}) async {
    final hub = await shopRows(sim.hub);
    final mine = await shopRows(client);
    final unsent = <String>{
      for (final line in await client.db.rawQuery(
        'SELECT DISTINCT tbl, row_uuid FROM change_log '
        'WHERE op = ${SyncSchema.opInsert}',
      ))
        '${SyncSchema.tableOf(line['tbl']! as int)}:'
            '${SyncSchema.uuidText(line['row_uuid'])}',
    };
    for (final table in SyncSchema.tables) {
      expect(
        mine[table]!
            .keys
            .where((uuid) => !unsent.contains('$table:$uuid'))
            .toSet(),
        hub[table]!.keys.toSet(),
        reason: '${reason ?? ''} $table: the same rows',
      );
      for (final MapEntry(key: uuid, value: row) in hub[table]!.entries) {
        expect(mine[table]![uuid], row, reason: '${reason ?? ''} $table $uuid');
      }
    }
    expect(await SyncStore(client.db).pendingCount(), 0,
        reason: 'no row is left waiting');
    expect(
      await client.db.rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
      reason: 'the client\'s links all point somewhere',
    );
    expect((await client.db.query('local_state')).single['paused'], 0);
  }

  group('joining a shop', () {
    test('the phone\'s data is replaced by the shop\'s; the phone stays '
        'itself — its install id, its name, its own settings — and gets its '
        'number, its block of document numbers and its place in the log',
        () async {
      final hub = sim.hub.db;
      final unit = await insertUnit(hub);
      final tea = await insertProduct(hub, name: 'Tea', unitId: unit);
      final ahmad = await insertCustomer(hub);
      final invoice = await insertInvoice(hub, invoiceNo: 1);
      await insertInvoiceItem(hub, invoiceId: invoice, productId: tea);
      await hub.update('counters', {'value': 1},
          where: 'name = ?', whereArgs: ['invoice_no']);
      await hub.insert('debt_transactions', {
        'customer_id': ahmad,
        'type': 'DEBT',
        'direction': 1,
        'amount_base_minor': 700,
        'invoice_id': invoice,
        'invoice_no': 1,
        'created_at': 1000,
        'recorded_at': 1000,
      });
      final hubSettings = SettingsRepository(hub);
      await hubSettings.setString(SettingsKeys.shopName, 'Al-Baraka');
      await hubSettings.setString(SettingsKeys.printerMac, 'AA:BB:CC');
      await hubSettings.setString(SettingsKeys.licenseState, 'hub-secret');
      await hubSettings.setString(SettingsKeys.appLanguage, 'tr');
      final hubHead = await SyncRepository(hub).head();

      late String installId;
      final client = await sim.join(
        'Counter 2',
        before: (phone) async {
          await insertProduct(phone.db, name: 'Only on the phone');
          final own = SettingsRepository(phone.db);
          await own.setString(SettingsKeys.appLanguage, 'en');
          await own.setString(SettingsKeys.printerMac, '11:22:33');
          await own.setString(SettingsKeys.shopName, 'My old shop');
          installId = (await phone.identity()).deviceId;
        },
      );

      // ---- The phone is itself, in its shop.
      final identity = await client.identity();
      expect(identity.deviceId, installId);
      expect(identity.deviceName, 'Counter 2');
      expect(identity.role, DeviceRole.client);
      expect(identity.deviceNo, 1);
      expect(identity.numberPrefix, 'B', reason: 'the Hub suggested one');
      expect(identity.shopId, (await sim.hub.identity()).shopId);
      final state = (await client.db.query('local_state')).single;
      expect(state['ro_mask'], SyncSchema.clientReadOnlyMask);
      expect(state['paused'], 0);

      // ---- Its data is the shop's.
      expect(
        await client.db.query('products', where: "name = 'Only on the phone'"),
        isEmpty,
      );
      await expectConverged(client);
      expect((await client.db.query('products')).single['name'], 'Tea');
      expect(await client.cursor(), greaterThanOrEqualTo(hubHead));

      // ---- Its own settings stayed; the Hub's own never arrived.
      final settings = SettingsRepository(client.db);
      expect(await settings.getString(SettingsKeys.appLanguage), 'en');
      expect(await settings.getString(SettingsKeys.printerMac), '11:22:33');
      expect(await settings.getString(SettingsKeys.shopName), 'Al-Baraka');
      expect(
        await client.db.query('settings',
            where: 'key = ?', whereArgs: [SettingsKeys.licenseState]),
        isEmpty,
        reason: 'a licence never leaves its device',
      );
      expect(
        await client.db.rawQuery('SELECT value FROM settings'),
        isNot(contains({'value': 'hub-secret'})),
      );

      // ---- Its numbers: its own block.
      final counters = {
        for (final row in await client.db.query('counters'))
          row['name']: (row['value'], row['block_end']),
      };
      for (final name in ['invoice_no', 'receipt_no', 'return_no', 'shift_no']) {
        expect(counters[name], (1000000000, 1999999999), reason: name);
      }

      // ---- Both sides wrote it down.
      final pairLine = (await hub.query('audit_log',
              where: 'action = ?', whereArgs: [AuditAction.devicePair.db]))
          .single;
      expect(pairLine['details'], contains('Counter 2'));
      final joinLine = (await client.db.query('audit_log',
              where: 'action = ?', whereArgs: [AuditAction.deviceJoin.db]))
          .single;
      expect(joinLine['details'], contains('souqi-backup-test.souqi'));
      expect(joinLine['device_id'], '1');

      // ---- The Hub knows its devices.
      final devices = await DeviceRepository(hub).devices();
      expect(devices.map((d) => (d.deviceNo, d.isHub, d.isActive)),
          [(0, true, true), (1, false, true)]);
      expect(devices.last.installId, installId);
      expect(devices.last.pulledSeq, greaterThanOrEqualTo(hubHead));
      // No copy of the shop is left lying around on the Hub.
      final work = Directory('${sim.root.path}/hub/work');
      expect(
        work.existsSync() ? work.listSync() : const <FileSystemEntity>[],
        isEmpty,
      );
    });

    test('"no" on the Hub, a full shop, or a connection lost half-way: the '
        'phone keeps everything it had, and the Hub has no device more',
        () async {
      Future<void> phoneUntouched(SimDevice phone) async {
        final identity = await phone.identity();
        expect(identity.role, DeviceRole.standalone);
        expect(identity.deviceNo, 0);
        expect(
          (await phone.db.query('products')).single['name'],
          'Only on the phone',
        );
        expect((await phone.db.query('local_state')).single['ro_mask'], 0);
        expect(File(phone.path).existsSync(), isTrue);
        expect(
          File('${File(phone.path).parent.path}/souqi.restore.db').existsSync(),
          isFalse,
          reason: 'no half-made copy stays behind',
        );
      }

      Future<void> onlyThePhone(SimDevice phone) =>
          insertProduct(phone.db, name: 'Only on the phone');

      // The owner says no.
      sim.approve = false;
      await expectLater(
        sim.join('A', before: onlyThePhone),
        throwsA(isA<SyncRefusedException>()
            .having((e) => e.reason, 'reason', SyncRefusal.declined)),
      );
      await phoneUntouched(sim.strays.last);
      sim.approve = true;

      // The licence allows one device: the Hub itself.
      sim.maxDevices = 1;
      await expectLater(
        sim.join('B', before: onlyThePhone),
        throwsA(isA<SyncRefusedException>()
            .having((e) => e.reason, 'reason', SyncRefusal.full)),
      );
      await phoneUntouched(sim.strays.last);
      sim.maxDevices = 5;

      // The connection is lost while the copy travels.
      await expectLater(
        sim.join(
          'C',
          before: onlyThePhone,
          onLink: (client, hub) => hub.onSend = (message) {
            if (message.type == SyncMessageType.snapshotChunk) hub.cut();
          },
        ),
        throwsA(isA<SyncLinkClosed>()),
      );
      await phoneUntouched(sim.strays.last);

      // The copy arrived, and then the app died before the swap.
      await expectLater(
        sim.join('D', before: onlyThePhone, fault: (step) {
          if (step == 'prepared') throw StateError('killed');
        }),
        throwsA(isA<StateError>()),
      );
      await phoneUntouched(sim.strays.last);

      // The Hub: device 0 alone; the two that got a yes were undone, and
      // their numbers are not given again.
      final devices = await DeviceRepository(sim.hub.db).devices();
      expect(devices.where((d) => d.isActive).map((d) => d.deviceNo), [0]);
      expect(await sim.hub.db.query('sync_peers'), isEmpty);
      final next = await sim.join('E');
      expect((await next.identity()).deviceNo,
          greaterThan(devices.map((d) => d.deviceNo).reduce(max)));
      await expectConverged(next);
    });

    test('a device that was removed is refused; added again it keeps its '
        'number', () async {
      final client = await sim.join('Counter 2');
      await insertProduct(sim.hub.db, name: 'Tea');
      expect((await sim.sync(client)).caughtUp, isTrue);

      expect(await DeviceRepository(sim.hub.db).revoke(1), isTrue);
      await insertProduct(sim.hub.db, name: 'After the removal');
      final refused = await sim.sync(client);
      expect(refused.refused, SyncRefusal.revoked);
      expect(refused.changed, 0);
      expect(
        await client.db.query('products', where: "name = 'After the removal'"),
        isEmpty,
      );
      expect(
        (await sim.hub.db.query('audit_log',
                where: 'action = ?',
                whereArgs: [AuditAction.deviceRevoke.db]))
            .single['details'],
        contains('Counter 2'),
      );
      // Removing it twice is nothing.
      expect(await DeviceRepository(sim.hub.db).revoke(1), isFalse);
      // The Hub is never removed.
      expect(await DeviceRepository(sim.hub.db).revoke(0), isFalse);

      // It leaves on its own screen: a shop of one device again, with the
      // copy it has.
      await DeviceRepository(client.db).leaveShop();
      final left = await client.identity();
      expect(left.role, DeviceRole.standalone);
      expect(left.deviceNo, 1, reason: 'its numbers go on where they were');
      expect((await client.db.query('local_state')).single['ro_mask'], 0);
      expect(await client.db.query('sync_state'), isEmpty);
      await insertProduct(client.db, name: 'Its own again');
    });
  });

  group('pulling', () {
    late SimDevice client;

    setUp(() async => client = await sim.join('Counter 2'));

    test('every kind of change of the Hub reaches the client: new rows, '
        'changed rows, deleted rows, rows that went with their parent, '
        'links a deleted parent cleared', () async {
      final hub = sim.hub.db;
      final unit = await insertUnit(hub);
      final tea = await insertProduct(hub, name: 'Tea', unitId: unit);
      final gone = await insertProduct(hub, name: 'Gone');
      final ahmad = await insertCustomer(hub);
      final invoice = await insertInvoice(hub, invoiceNo: 1);
      final item =
          await insertInvoiceItem(hub, invoiceId: invoice, productId: gone);
      await hub.insert('product_level_prices',
          {'product_id': gone, 'level_id': 2, 'price_minor': 900});
      await hub.insert('debt_transactions', {
        'customer_id': ahmad,
        'type': 'DEBT',
        'direction': 1,
        'amount_base_minor': 700,
        'invoice_id': invoice,
        'invoice_no': 1,
        'created_at': 1000,
        'recorded_at': 1000,
      });
      expect((await sim.sync(client)).caughtUp, isTrue);
      await expectConverged(client, reason: 'after the inserts');
      expect(item, isPositive);

      // Changes, a delete with a cascade and a cleared link, a delete of
      // an invoice under a ledger entry.
      await hub.update('products', {'price_minor': 2500, 'unit_id': null},
          where: 'id = ?', whereArgs: [tea]);
      await hub.delete('products', where: 'id = ?', whereArgs: [gone]);
      await hub.delete('invoices', where: 'id = ?', whereArgs: [invoice]);
      await SettingsRepository(hub).setString(SettingsKeys.shopName, 'New');
      final result = await sim.sync(client);
      expect(result.caughtUp, isTrue);
      expect(result.tables, containsAll(['products', 'invoices', 'settings']));
      await expectConverged(client, reason: 'after the changes');
      expect(await client.db.query('invoice_items'), isEmpty);
      expect(await client.db.query('product_level_prices'), isEmpty);
      final entry = (await client.db.query('debt_transactions')).single;
      expect(entry['invoice_id'], isNull);
      expect(entry['row_version'], 1,
          reason: 'a link its parent cleared is no change of the entry');

      // Nothing the sync wrote is a change MADE on the client.
      expect(
        (await SyncRepository(client.db).changes())
            .where((e) => e.table != 'audit_log'),
        isEmpty,
      );
      // Nothing new: a connection that brings nothing.
      final quiet = await sim.sync(client);
      expect(quiet.caughtUp, isTrue);
      expect(quiet.changed, 0);
    });

    test('invariant 7: a batch applied twice changes nothing — neither when '
        'it simply arrives again, nor when the position was lost',
        () async {
      final ops = ShopOps(sim.hub.db, Random(7));
      for (var i = 0; i < 120; i++) {
        await ops.step();
      }
      final reader = SyncReader(sim.hub.db);
      final applier = SyncApplier(client.db);
      var cursor = await client.cursor();
      while (true) {
        final batch = await reader.read(after: cursor, limit: 25);
        final first = await applier.apply(batch);
        expect(first.accepted, isTrue);
        final before = await canonical(client.db);
        final log = await SyncRepository(client.db).changeCount();

        // The same answer arrives a second time.
        final again = await applier.apply(batch);
        expect(again.accepted, batch.from == batch.upTo);
        expect(again.changed, 0);
        // The position was lost (it cannot be — but if): applied in full
        // again, it writes nothing.
        final forced = await applyAgain(client, batch);
        expect(forced.accepted, isTrue);
        expect(forced.changed, 0, reason: 'batch ${batch.from}..${batch.upTo}');
        expect(await canonical(client.db), before);
        expect(await SyncRepository(client.db).changeCount(), log);

        cursor = batch.upTo;
        if (batch.reachesHead) break;
      }
      await expectConverged(client);
    });

    test('a connection cut after any message: the next one goes on, and the '
        'client ends where the Hub is', () async {
      final ops = ShopOps(sim.hub.db, Random(11));
      for (var round = 0; round < 6; round++) {
        for (var i = 0; i < 40; i++) {
          await ops.step();
        }
        final result = await sim.syncThroughCuts(client);
        expect(result.caughtUp, isTrue, reason: 'round $round');
        expect(result.stuck, isEmpty, reason: 'round $round');
        await expectConverged(client, reason: 'round $round');
        // The app is killed now and then.
        if (round.isOdd) await client.restart();
      }
    });

    test('the order rows travel in: a shift closed after its cash was '
        'counted, codes that traded places, a row and the parent it was '
        'moved to — all arrive in a state the client\'s own rules accept',
        () async {
      final hub = sim.hub.db;
      // A shift is opened, cash moves, it is closed — and then noted on.
      final shifts = ShiftRepository(hub);
      final opened = await shifts.open(openingMinor: {'SYP': 5000});
      await shifts.cashIn(
        shiftId: opened.id,
        amountMinor: 700,
        currencyCode: 'SYP',
        reason: 'change',
      );
      client.batchLimit = 1;
      expect((await sim.sync(client)).caughtUp, isTrue);
      await shifts.close(
        opened.id,
        counts: const [ShiftCount(currencyCode: 'SYP', countedMinor: 5700)],
      );
      // Two products trade their codes.
      final a = await insertProduct(hub, name: 'A', code: '1');
      final b = await insertProduct(hub, name: 'B', code: '2');
      expect((await sim.sync(client)).caughtUp, isTrue);
      await hub.update('products', {'code': null},
          where: 'id = ?', whereArgs: [a]);
      await hub.update('products', {'code': '1'},
          where: 'id = ?', whereArgs: [b]);
      await hub.update('products', {'code': '2'},
          where: 'id = ?', whereArgs: [a]);
      // B is then renamed: its newest line is after A's.
      await hub.update('products', {'name': 'B2'},
          where: 'id = ?', whereArgs: [b]);
      await hub.update('products', {'name': 'A2'},
          where: 'id = ?', whereArgs: [a]);
      // An account made for one customer, then a newer customer is made
      // and an older row is changed after it.
      final first = await insertCustomer(hub, name: 'First');
      final account = await hub.insert('customer_accounts', {
        'customer_id': first,
        'account_number': 'Z-1',
        'account_number_norm': 'z1',
        'created_at': 1,
      });
      await hub.update('customers', {'notes': 'later'},
          where: 'id = ?', whereArgs: [first]);
      await hub.update('customer_accounts', {'label': 'home'},
          where: 'id = ?', whereArgs: [account]);

      for (final limit in [1, 2, 3]) {
        client.batchLimit = limit;
        final result = await sim.syncThroughCuts(client);
        expect(result.caughtUp, isTrue);
        expect(result.stuck, isEmpty);
        expect(result.waiting, 0);
      }
      await expectConverged(client);
      final closed = (await client.db.query('shifts')).single;
      expect(closed['closed_at'], isNotNull);
    });

    test('rows that wait for each other get in: a user who changed their '
        'own record, two users each changed by the other — one row a '
        'connection', () async {
      final hub = sim.hub.db;
      final owner = (await hub.query('roles',
              columns: ['id'], where: "preset_key = 'OWNER'"))
          .first['id']! as int;
      final sync = SyncRepository(hub);
      Future<int> user(String name, {bool primary = false}) =>
          hub.insert('users', {
            'name': name,
            'role_id': owner,
            'is_primary': primary ? 1 : 0,
          });
      Future<void> colour(int id, int value) => hub.update(
          'users', {'color': value},
          where: 'id = ?', whereArgs: [id]);

      final a = await user('A', primary: true);
      final b = await user('B');
      await sync.setCurrentUser(a);
      await colour(b, 1);
      await sync.setCurrentUser(b);
      await colour(a, 2);
      final c = await user('C');
      await sync.setCurrentUser(c);
      await colour(c, 3);
      await sync.setCurrentUser(null);

      client.batchLimit = 1;
      final result = await sim.syncThroughCuts(client);
      expect(result.caughtUp, isTrue);
      expect(result.stuck, isEmpty);
      await expectConverged(client);
      final users = {
        for (final row in await client.db.query('users'))
          row['name']: row,
      };
      expect(users['A']!['updated_by_user_id'], users['B']!['id']);
      expect(users['B']!['updated_by_user_id'], users['A']!['id']);
      expect(users['C']!['updated_by_user_id'], users['C']!['id']);
      expect(
        (await SyncRepository(client.db).changes())
            .where((e) => e.table != 'audit_log'),
        isEmpty,
        reason: 'the link filled in later is no change made here',
      );
    });

    test('a row that waits for a row the Hub then deleted does not wait '
        'for ever: it goes with it, or goes on without the link', () async {
      final hub = sim.hub.db;
      final reader = SyncReader(hub);
      final applier = SyncApplier(client.db);
      final customer = await insertCustomer(hub, name: 'Soon gone');
      final product = await insertProduct(hub, name: 'Late');
      final invoice = await insertInvoice(hub, invoiceNo: 1);
      await hub.update('invoices', {'customer_id': customer},
          where: 'id = ?', whereArgs: [invoice]);
      await insertInvoiceItem(hub, invoiceId: invoice, productId: product);
      // The customer's and the product's own lines are made the NEWEST:
      // the invoice and its line travel before them.
      await hub.update('customers', {'notes': 'x'},
          where: 'id = ?', whereArgs: [customer]);
      await hub.update('products', {'price_minor': 77},
          where: 'id = ?', whereArgs: [product]);

      var cursor = await client.cursor();
      Future<ApplyResult> next(int limit) async {
        final batch = await reader.read(after: cursor, limit: limit);
        final result = await applier.apply(batch);
        expect(result.accepted, isTrue);
        cursor = batch.upTo;
        return result;
      }

      final first = await next(2);
      expect(first.waiting, 2, reason: 'the invoice and its line');
      expect(await client.db.query('invoices'), isEmpty);

      // Neither ever arrives as it was. On the Hub the customer is deleted
      // (the invoice loses the link, and no line says so), then the invoice
      // (its line goes along, and no line says so), and the product
      // changes once more.
      await hub.delete('customers', where: 'id = ?', whereArgs: [customer]);
      await hub.delete('invoices', where: 'id = ?', whereArgs: [invoice]);
      await hub.update('products', {'price_minor': 78},
          where: 'id = ?', whereArgs: [product]);

      // The customer's tombstone: the invoice goes on without a customer.
      final second = await next(1);
      expect((await client.db.query('invoices')).single['customer_id'], isNull);
      expect(second.waiting, 1, reason: 'the line still waits for its product');
      // The invoice's tombstone: the line that waited goes with it.
      final third = await next(1);
      expect(third.waiting, 0);
      expect(await client.db.query('invoices'), isEmpty);
      // The product.
      await next(1);
      expect(cursor, await SyncRepository(hub).head());
      expect(await SyncStore(client.db).pendingCount(), 0);
      await expectConverged(client);
      expect(await client.db.query('invoice_items'), isEmpty);
      expect((await client.db.query('products')).single['price_minor'], 78);
    });

    test('a link the schema never declared does not outlive its row: the '
        'audit lines of a deleted product point at nothing — on the Hub '
        'and on the client — and not at the product that gets its id next',
        () async {
      final hub = sim.hub.db;
      final audit = AuditRepository(hub);
      await insertProduct(hub, name: 'Stays');
      final gone = await insertProduct(hub, name: 'Gone');
      final buyer = await insertCustomer(hub, name: 'Buyer');
      await audit.log(AuditAction.codeLookup,
          productId: gone, productName: 'Gone');
      await audit.log(AuditAction.codeLookup,
          entityType: 'product', entityId: gone);
      await audit.log(AuditAction.codeLookup,
          entityType: 'customer', entityId: buyer);
      // A subject of a kind that is no row: the number stays what it is.
      await audit.log(AuditAction.codeLookup,
          entityType: 'price_change', entityId: gone);
      expect((await sim.sync(client)).caughtUp, isTrue);
      await expectConverged(client, reason: 'before the delete');

      final lines = await SyncRepository(hub).changeCount();
      await hub.delete('products', where: 'id = ?', whereArgs: [gone]);
      await hub.delete('customers', where: 'id = ?', whereArgs: [buyer]);
      expect(await SyncRepository(hub).changeCount(), lines + 2,
          reason: 'two tombstones; no line for the audit lines');
      // A line written about a row that is already gone.
      await audit.log(AuditAction.codeLookup,
          productId: gone, productName: 'Gone', entityType: 'product',
          entityId: gone);
      // The newest product was deleted: SQLite hands its id out again.
      final next = await insertProduct(hub, name: 'Next');
      expect(next, gone);

      for (final db in [hub, client.db]) {
        if (identical(db, client.db)) {
          expect((await sim.sync(client)).caughtUp, isTrue);
        }
        // The lines of this test (the shop's first steps wrote some too).
        final rows = await db.query('audit_log',
            where: 'action = ?', whereArgs: [AuditAction.codeLookup.db]);
        expect(rows, hasLength(5));
        expect({for (final row in rows) row['product_id']}, {null});
        // Only the number that is no link is still there — on the Hub: a
        // number that names no row of the shop does not travel
        // (SyncSpec.auditEntityTables).
        expect(
          [
            for (final row in rows)
              if (row['entity_id'] != null)
                (row['entity_type'], row['entity_id']),
          ],
          identical(db, hub) ? [('price_change', gone)] : isEmpty,
        );
        expect({for (final row in rows) row['row_version']}, {1});
      }
      await expectConverged(client, reason: 'after the delete');
    });

    test('the Hub says "there is more" on an open connection, and the '
        'client takes it', () async {
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final hubSession = HubSession(
        db: sim.hub.db,
        link: hubEnd,
        host: sim.host,
        peerDeviceNo: 1,
      );
      final serving = hubSession.run();
      var caughtUp = 0;
      final applied = <ApplyResult>[];
      final session = _client(client, clientEnd, onCaughtUp: () => caughtUp++,
          onApplied: applied.add);
      final running = session.run();
      await _until(() => caughtUp == 1);

      await insertProduct(sim.hub.db, name: 'Fresh');
      await hubSession.notify(await SyncRepository(sim.hub.db).head());
      await _until(() => caughtUp == 2);
      expect(
        await client.db.query('products', where: "name = 'Fresh'"),
        hasLength(1),
      );
      // Told twice about the same head: asked once.
      final sent = hubEnd.sent;
      await hubSession.notify(await SyncRepository(sim.hub.db).head());
      expect(hubEnd.sent, sent);

      clientEnd.cut();
      await running;
      await serving;
      await expectConverged(client);
    });

    test('shop time: a client whose clock is an hour behind the Hub\'s '
        'stamps its rows in the Hub\'s time', () async {
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final host = HubHost(
        appVersion: Sim.appVersion,
        factory: databaseFactoryFfi,
        workDir: sim.host.workDir,
        maxDevices: sim.host.maxDevices,
        shopName: sim.host.shopName,
        approve: sim.host.approve,
        now: () => DateTime.now().add(const Duration(hours: 1)),
      );
      final serving = HubSession(
        db: sim.hub.db,
        link: hubEnd,
        host: host,
        peerDeviceNo: 1,
      ).run();
      var done = false;
      final running = _client(client, clientEnd, onCaughtUp: () => done = true)
          .run();
      await _until(() => done);
      clientEnd.cut();
      await running;
      await serving;

      final offset = (await client.db.query('local_state'))
          .single['clock_offset_ms']! as int;
      expect(offset, closeTo(3600000, 5000));
      final id = await insertInvoice(client.db, invoiceNo: 1000000001);
      final row =
          (await client.db.query('invoices', where: 'id = ?', whereArgs: [id]))
              .single;
      expect(
        row['updated_at'],
        closeTo(DateTime.now().millisecondsSinceEpoch + 3600000, 10000),
      );
      // A clock that agrees again goes back to no correction.
      expect((await sim.sync(client)).caughtUp, isTrue);
      expect(
        (await client.db.query('local_state')).single['clock_offset_ms'],
        0,
      );
    });
  });

  group('a client on its own', () {
    late SimDevice client;

    setUp(() async => client = await sim.join('Counter 2'));

    test('sells while the Hub is away: its invoice is its own — its number '
        'from its own block, its series number 1 —, its log keeps it '
        'whatever is tidied, and at the next connection it goes up to the '
        'Hub while what the Hub changed comes down (app 1.4b)', () async {
      final tea = await insertProduct(sim.hub.db, name: 'Tea');
      expect((await sim.sync(client)).caughtUp, isTrue);

      final local = (await client.db.query('products')).single['id']! as int;
      final id = await client.db.transaction((txn) async {
        await txn.rawUpdate(
            "UPDATE counters SET value = value + 1 WHERE name = 'invoice_no'");
        final no = (await txn.query('counters',
                where: "name = 'invoice_no'"))
            .single['value']! as int;
        final invoice = await insertInvoice(txn, invoiceNo: no);
        await insertInvoiceItem(txn, invoiceId: invoice, productId: local);
        return invoice;
      });
      final sold =
          (await client.db.query('invoices', where: 'id = ?', whereArgs: [id]))
              .single;
      expect(sold['invoice_no'], 1000000001);
      expect(sold['series_no'], 1);
      expect(sold['series_prefix'], 'B');
      expect(sold['device_id'], '1');

      // The client's log holds its sale — and compacting never drops it.
      final sync = SyncRepository(client.db);
      await sync.compact(keepFor: Duration.zero, maxLines: 1);
      expect(
        (await sync.changes()).map((e) => e.table),
        containsAll(['invoices', 'invoice_items']),
      );

      await sim.hub.db.update('products', {'price_minor': 7777},
          where: 'id = ?', whereArgs: [tea]);
      await insertInvoice(sim.hub.db, invoiceNo: 1);
      expect((await sim.sync(client)).caughtUp, isTrue);
      await expectConverged(client);

      expect((await client.db.query('products')).single['price_minor'], 7777);
      expect(await client.db.query('invoices'), hasLength(2));
      // The Hub has the client's sale, as it was made (app 1.4b)…
      final onHub = (await sim.hub.db
              .query('invoices', where: 'uuid = ?', whereArgs: [sold['uuid']]))
          .single;
      expect(onHub['invoice_no'], 1000000001);
      expect(onHub['series_no'], 1);
      expect(onHub['series_prefix'], 'B');
      expect(onHub['device_id'], '1');
      expect(await sim.hub.db.query('invoices'), hasLength(2));
      // …and the client has let go of the lines the Hub acknowledged.
      expect(await sync.changes(), isEmpty);
    });

    test('may not change what is the Hub\'s — the database itself says no — '
        'and may change what is its own', () async {
      await insertProduct(sim.hub.db, name: 'Tea');
      expect((await sim.sync(client)).caughtUp, isTrue);
      Matcher hubOnly() => throwsA(isA<DatabaseException>().having(
          (e) => '$e', 'message', contains(SyncSchema.hubOnlyError)));

      // The main device's alone (app 1.4b): units, categories, currencies,
      // users and roles, card codes, the shop's settings.
      await expectLater(insertUnit(client.db), hubOnly());
      await expectLater(
        client.db.insert(
            'expense_categories', {'name': 'Mine', 'created_at': 1}),
        hubOnly(),
      );
      await expectLater(
        client.db.update('currencies', {'rate_num': 5}),
        hubOnly(),
      );
      await expectLater(client.db.insert('roles', {'name': 'Mine'}), hubOnly());
      await expectLater(
        client.db.insert('voucher_batches',
            {'product_id': 1, 'created_at': 1, 'code_count': 1}),
        hubOnly(),
      );
      await expectLater(
        client.db.insert(
            'settings', {'key': 'shop_name', 'value': 'x', 'updated_at': 1}),
        hubOnly(),
      );
      // Nothing of the Hub's was changed by the attempts.
      await expectConverged(client);
      // Its own: a printer, a sale, an audit line — and, since 1.4b, the
      // catalog, customers and the ledger.
      await client.db.insert('settings',
          {'key': SettingsKeys.printerName, 'value': 'x', 'updated_at': 1});
      await insertInvoice(client.db, invoiceNo: 1000000001);
      await client.db
          .insert('audit_log', {'created_at': 1, 'action': 'ZZ'});
      await insertProduct(client.db, name: 'Mine');
      await client.db.update('products', {'price_minor': 1});
      final customer = await insertCustomer(client.db);
      await client.db.insert('debt_transactions', {
        'customer_id': customer,
        'type': 'MANUAL_DEBT',
        'direction': 1,
        'amount_base_minor': 100,
        'created_at': 1,
        'recorded_at': 1,
      });
    });

    test('behind the Hub\'s log: its own work goes up FIRST, then it '
        'RECONCILES (app 1.4.3; it was "join again") — and nothing of its '
        'own is touched', () async {
      await insertInvoice(client.db, invoiceNo: 1000000001);
      for (var i = 0; i < 5; i++) {
        await insertProduct(sim.hub.db, name: 'P$i');
      }
      // The Hub cut its log past the client's position (it cannot while
      // the device is one of its devices — unless the device was away
      // longer than the Hub keeps lines).
      final head = await SyncRepository(sim.hub.db).head();
      await sim.hub.db.delete('change_log');
      await sim.hub.db.insert('counters',
          {'name': SyncRepository.floorCounter, 'value': head});
      final result = await sim.sync(client);
      expect(result.refused, isNull);
      expect(result.caughtUp, isTrue);
      // The same epoch: the main device is the truth, compared row by row.
      expect(result.reconciled?.mode, 'same');
      expect(await client.db.query('invoices'), hasLength(1));
      // The sale was not held back by it: the Hub has it, and the client
      // has nothing left to send.
      expect(await sim.hub.db.query('invoices'), hasLength(1));
      expect((await SyncRepository(client.db).pendingUploads()).isEmpty, isTrue);
      await expectConverged(client);
    });
  });

  group('who the Hub talks to', () {
    Future<SyncRefusedException?> hello(
      Map<String, Object?> body, {
      int peer = 1,
    }) async {
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final serving = HubSession(
        db: sim.hub.db,
        link: hubEnd,
        host: sim.host,
        peerDeviceNo: peer,
      ).run();
      await clientEnd.send(SyncMessage.json(SyncMessageType.hello, body));
      SyncRefusedException? refusal;
      await for (final message in clientEnd.messages) {
        if (message.type == SyncMessageType.refused) {
          final json = message.json;
          refusal = SyncRefusedException(
              SyncRefusal.parse(json['reason']), json);
        }
        break;
      }
      clientEnd.cut();
      await serving;
      return refusal;
    }

    test('an older app, another shop, a device it does not know, a device '
        'under another device\'s key: refused, each with its reason',
        () async {
      final client = await sim.join('Counter 2');
      final identity = await client.identity();
      Map<String, Object?> good() => {
            'v': SyncProtocol.version,
            'shop': SyncSchema.uuidText(identity.shopId),
            'no': 1,
            'install': identity.deviceId,
            'name': 'Counter 2',
            'app': Sim.appVersion,
            'schema': AppDatabase.schemaVersion,
            'cursor': 0,
          };
      expect(await hello(good()), isNull);
      final older = await hello({...good(), 'schema': 13});
      expect(older!.reason, SyncRefusal.version);
      expect(older.details['app'], Sim.appVersion,
          reason: 'the Hub says which version it runs');
      expect((await hello({...good(), 'v': 99}))!.reason, SyncRefusal.version);
      // App 1.4.1 (protocol 2) at a 1.4.2 Hub: "update the app", not an
      // error — and the Hub says which version it runs.
      final previous = await hello({...good(), 'v': 2, 'app': '1.4.1+9'});
      expect(previous!.reason, SyncRefusal.version);
      expect(previous.details['app'], Sim.appVersion);
      // The same for app 1.4.2 (protocol 3) at a 1.4.3 Hub (protocol 4):
      // the two do not mix — a 1.4.2 device does not know that it may be
      // let in to hand in, nor how to ask for an invoice.
      expect(SyncProtocol.version, 13);
      final last = await hello({...good(), 'v': 3, 'app': '1.4.2+10'});
      expect(last!.reason, SyncRefusal.version);
      expect(last.details['app'], Sim.appVersion);
      expect(last.details['handed_in'], isNull);
      // And for app 1.4.4 (protocol 5) at a 1.4.5 main device (protocol
      // 6, permissions v2): a 1.4.4 counter would read the new roles as if
      // nothing had changed — "update the app", it stays a device of the
      // shop and goes on selling.
      final before145 = await hello({...good(), 'v': 5, 'app': '1.4.4+12'});
      expect(before145!.reason, SyncRefusal.version);
      expect(before145.details['app'], Sim.appVersion);
      expect(before145.details['handed_in'], isNull);
      // And for app 2.0.3 (protocol 10, schema 15) at a 2.0.4 main device
      // (the activity log).
      final before204 = await hello(
        {...good(), 'v': 10, 'schema': 15, 'app': '2.0.3+19'},
      );
      expect(before204!.reason, SyncRefusal.version);
      expect(before204.details['app'], Sim.appVersion);
      // And for app 2.0.4 (protocol 11, the same schema) at a 2.0.5 main
      // device (supplier merges, stocktakes opened on a counter).
      final before205 = await hello({...good(), 'v': 11, 'app': '2.0.4+20'});
      expect(before205!.reason, SyncRefusal.version);
      expect(before205.details['app'], Sim.appVersion);
      // And for app 2.0.5 (protocol 12, schema 16) at a 2.0.6 main device
      // (purchase orders, expiry dates).
      final before206 = await hello(
        {...good(), 'v': 12, 'schema': 16, 'app': '2.0.5+21'},
      );
      expect(before206!.reason, SyncRefusal.version);
      expect(before206.details['app'], Sim.appVersion);
      expect(
        (await hello({...good(), 'shop': '00' * 16}))!.reason,
        SyncRefusal.wrongShop,
      );
      expect(
        (await hello({...good(), 'no': 2}))!.reason,
        SyncRefusal.unknownDevice,
        reason: 'the key says device 1, the message says 2',
      );
      expect(
        (await hello({...good(), 'no': 9}, peer: 9))!.reason,
        SyncRefusal.unknownDevice,
      );
      // A device must say hello before it asks for anything.
      final (clientEnd, hubEnd) = MemoryLink.pair();
      final serving = HubSession(
        db: sim.hub.db,
        link: hubEnd,
        host: sim.host,
        peerDeviceNo: 1,
      ).run();
      await clientEnd
          .send(SyncMessage.json(SyncMessageType.pull, {'after': 0}));
      final answer = await clientEnd.messages.first;
      expect(answer.type, SyncMessageType.refused);
      await serving;
    });

    test('the name a device gives itself reaches the Hub\'s list — and '
        'through it every other device', () async {
      final a = await sim.join('Counter 2');
      final b = await sim.join('Counter 3');
      expect((await b.identity()).deviceNo, 2);
      expect((await b.identity()).numberPrefix, 'C');
      await SyncRepository(a.db).setDeviceName('Front desk');
      expect((await sim.sync(a)).caughtUp, isTrue);
      expect((await sim.sync(b)).caughtUp, isTrue);
      expect(
        (await DeviceRepository(b.db).devices()).map((d) => d.name),
        ['Main', 'Front desk', 'Counter 3'],
      );
      // What B sent up on its visit (the line that says it joined) reaches
      // A at A's next.
      expect((await sim.sync(a)).caughtUp, isTrue);
      await expectConverged(a);
      await expectConverged(b);
    });
  });

  group('the Hub', () {
    test('becoming one changes nothing of the shop: its numbers go on, its '
        'card codes become its own, and it keeps every line a device has '
        'not pulled', () async {
      // (The simulator's Hub was made a Hub with an empty shop; this one
      // has a shop first.)
      final phone = await SimDevice.open(sim, 'shop');
      sim.strays.add(phone);
      final db = phone.db;
      final card = await insertProduct(db, name: 'Card', soldFromCodeStock: 1);
      final batch = await insertVoucherBatch(db, productId: card);
      await insertVoucherCode(db,
          productId: card, batchId: batch, codeHash: 'a');
      await insertInvoice(db, invoiceNo: 41);
      await db.update('counters', {'value': 41},
          where: 'name = ?', whereArgs: ['invoice_no']);
      final rows = await canonical(db, skipTables: {'audit_log', 'devices'});
      expect((await db.query('voucher_codes')).single['reserved_device_id'],
          isNull);

      await DeviceRepository(db).becomeHub(
        publicKey: phone.publicKey,
        appVersion: Sim.appVersion,
      );
      final identity = await phone.identity();
      expect(identity.role, DeviceRole.hub);
      expect(identity.deviceNo, 0);
      expect(identity.shopId, hasLength(16));
      final code = (await db.query('voucher_codes')).single;
      expect(code['reserved_device_id'], '0');
      expect(code['row_version'], 1, reason: 'not a change of the code');
      final after = await canonical(db, skipTables: {'audit_log', 'devices'});
      after['voucher_codes']!.values.single['reserved_device_id'] = null;
      expect(after, rows);
      expect(
        (await db.query('counters', where: "name = 'invoice_no'"))
            .single['value'],
        41,
      );
      // A code loaded from now on is the Hub's at once.
      await insertVoucherCode(db,
          productId: card, batchId: batch, codeHash: 'b');
      expect(
        (await db.query('voucher_codes', where: "code_hash = 'b'"))
            .single['reserved_device_id'],
        '0',
      );
      // Twice is refused.
      await expectLater(
        DeviceRepository(db)
            .becomeHub(publicKey: phone.publicKey, appVersion: 'x'),
        throwsA(isA<WrongDeviceRoleException>()),
      );

      // And back: a shop of one device, nothing lost.
      await DeviceRepository(db).stopBeingHub();
      expect((await phone.identity()).role, DeviceRole.standalone);
      expect(await db.query('devices'), isEmpty);
      expect(await db.query('invoices'), hasLength(1));
    });

    test('compacting keeps what a device still has to pull, and lets go of '
        'what every device has', () async {
      final a = await sim.join('Counter 2');
      final b = await sim.join('Counter 3');
      final sync = SyncRepository(sim.hub.db);
      for (var i = 0; i < 10; i++) {
        await insertProduct(sim.hub.db, name: 'P$i');
      }
      expect((await sim.sync(a)).caughtUp, isTrue);
      // B has not pulled: nothing after B's position may go.
      final bAt = await b.cursor();
      await sync.compact();
      expect(
        (await sync.changes()).where((e) => e.seq > bAt).length,
        greaterThanOrEqualTo(10),
      );
      expect((await sim.sync(b)).caughtUp, isTrue);
      await expectConverged(b);
      // Both say "everything after head" at their next visit (one more for
      // what each sent up itself at its first: the line that says it
      // joined is news to the other); then the lines can go, and both
      // still converge afterwards.
      for (var visit = 0; visit < 2; visit++) {
        expect((await sim.sync(a)).caughtUp, isTrue);
        expect((await sim.sync(b)).caughtUp, isTrue);
      }
      await sync.compact();
      expect(await sync.changeCount(), 0);
      await insertProduct(sim.hub.db, name: 'After');
      expect((await sim.sync(a)).caughtUp, isTrue);
      expect((await sim.sync(b)).caughtUp, isTrue);
      await expectConverged(a);
      await expectConverged(b);
    });

    test('the copy for a joining device carries nothing that is the Hub\'s '
        'own', () async {
      final hub = sim.hub.db;
      await insertProduct(hub, name: 'Tea');
      final settings = SettingsRepository(hub);
      await settings.setString(SettingsKeys.printerMac, 'AA:BB');
      await settings.setString(SettingsKeys.licenseCode, 'CODE');
      await settings.setString(SettingsKeys.licenseState, 'STATE');
      await settings.setString(SettingsKeys.pinFailedAttempts, '3');
      final path = '${sim.root.path}/copy.db';
      final info =
          await ShopCopy.make(hub, path, factory: databaseFactoryFfi);
      expect(info.seq, await SyncRepository(hub).head());
      expect(info.size, File(path).lengthSync());
      final copy = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      final keys = {
        for (final row in await copy.query('settings')) row['key'],
      };
      expect(keys.intersection(SettingsKeys.localKeys.toSet()), isEmpty);
      for (final table in [
        'local_state',
        'change_log',
        'sync_state',
        'sync_peers',
        'counters',
        'user_pin_guards',
        'deleted_rows',
      ]) {
        expect(await copy.query(table), isEmpty, reason: table);
      }
      expect(await copy.query('products'), hasLength(1));
      expect(await copy.query('devices'), hasLength(1));
      await copy.close();
    });
  });
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 2000 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  if (!done()) fail('timed out');
}

ClientSession _client(
  SimDevice client,
  MemoryLink link, {
  void Function()? onCaughtUp,
  void Function(ApplyResult result)? onApplied,
}) =>
    ClientSession(
      db: client.db,
      link: link,
      appVersion: Sim.appVersion,
      events: ClientEvents(
        onApplied: onApplied,
        onCaughtUp: (_) => onCaughtUp?.call(),
      ),
    );
