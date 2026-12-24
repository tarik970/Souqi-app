import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/audit_repository.dart';
import 'package:souqi/data/repositories/counter_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_reader.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/shift.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import '../data/quick_database.dart';
import 'ops_14d.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// EPOCH + RECONCILE (app 1.4.3, `lib/data/sync/reconcile.dart`), against
/// the simulator: the app's own sessions, real database files.
///
/// A device follows its main device by a position in that device's log.
/// When the log is not the log the position refers to (the main device was
/// put back from a backup, another device became the main device — both
/// raise the EPOCH) or no longer reaches back to it (the device was away
/// longer than the log is kept — the same epoch), the two compare what they
/// HOLD and afterwards the device follows the log again.
void main() {
  setUpAll(sqfliteFfiInit);

  // ---- The tools of this file --------------------------------------------

  /// What a person would do to the main device: a backup (the database
  /// file, as the backup holds it) …
  Future<File> backup(SimDevice device) async {
    await device.database.close();
    final copy = File('${device.path}.backup-${DateTime.now().microsecondsSinceEpoch}');
    await File(device.path).copy(copy.path);
    device.database =
        await AppDatabase.open(factory: quickDatabaseFactory, path: device.path);
    return copy;
  }

  /// … and putting it back on the main device of a paired shop: the file
  /// comes back, the document counters stay at the higher of the two (what
  /// the restore of app 1.4.3 does — agent `arch`), and THE EPOCH GOES UP
  /// (`Reconcile.raiseEpoch`, above the epoch of the database replaced).
  Future<void> restore(SimDevice hub, File copy) async {
    final live = {
      for (final row in await hub.db.query('counters'))
        row['name']! as String: row['value'],
    };
    final epoch = (await hub.identity()).epoch;
    await hub.database.close();
    await copy.copy(hub.path);
    hub.database =
        await AppDatabase.open(factory: quickDatabaseFactory, path: hub.path);
    await hub.db.transaction((txn) async {
      for (final name in const [
        CounterRepository.invoiceNo,
        CounterRepository.receiptNo,
        CounterRepository.returnNo,
        CounterRepository.shiftNo,
      ]) {
        final value = live[name];
        if (value is! int) continue;
        final updated = await txn.rawUpdate(
          'UPDATE counters SET value = ? WHERE name = ? AND value < ?',
          [value, name, value],
        );
        if (updated == 0 &&
            (await txn.query('counters', where: 'name = ?', whereArgs: [name]))
                .isEmpty) {
          await txn.insert('counters', {'name': name, 'value': value});
        }
      }
      await Reconcile.raiseEpoch(txn, above: epoch);
    });
  }

  Future<Set<String>> uuids(SimDevice device, String table) async => {
        for (final row in await device.db.query(table, columns: ['uuid']))
          SyncSchema.uuidText(row['uuid']),
      };

  Future<List<Map<String, Object?>>> notes(SimDevice device, String action) async => [
        for (final row in await device.db.query('audit_log',
            where: 'action = ?', whereArgs: [action], orderBy: 'id'))
          (jsonDecode(row['details']! as String) as Map).cast<String, Object?>(),
      ];

  /// The shop's money, the same on every device.
  Future<void> expectSameMoney(Sim sim, List<SimDevice> devices) async {
    final hub = await SimShop.balances(sim.hub.db);
    final sold = await _sold(sim.hub);
    for (final device in devices) {
      expect(await SimShop.balances(device.db), hub, reason: device.name);
      expect(await _sold(device), sold, reason: device.name);
    }
  }

  /// The rows of [tables] are the same on [device] as on the main device —
  /// content AND stamps (the compare trusts that equal stamps mean equal
  /// rows).
  Future<void> expectSameRows(
    Sim sim,
    SimDevice device,
    List<String> tables,
  ) async {
    final hub = await shopRows(sim.hub);
    final mine = await shopRows(device);
    for (final table in tables) {
      expect(mine[table], hub[table], reason: '${device.name}: $table');
    }
  }

  /// A shift opened through the app's own repository on [device]; its id
  /// there.
  Future<int> openShift(SimDevice device) async =>
      (await ShiftRepository(device.db).open(openingMinor: {'SYP': 5000})).id;

  /// Cash in, then the shift is counted and closed (the close writes its
  /// `shift_cash` rows once more).
  Future<void> closeShift(SimDevice device, int id) async {
    final shifts = ShiftRepository(device.db);
    await shifts.cashIn(
        shiftId: id, amountMinor: 700, currencyCode: 'SYP', reason: 'change');
    await shifts.close(id,
        counts: [const ShiftCount(currencyCode: 'SYP', countedMinor: 6000)]);
  }

  // ---- The greeting ------------------------------------------------------

  group('the epoch at the greeting', () {
    late Sim sim;
    late SimShop shop;
    late SimDevice c2;
    late String tea;

    setUp(() async {
      sim = await Sim.open();
      shop = SimShop(sim);
      tea = await shop.product(sim.hub, 'Tea');
      c2 = await sim.join('Counter 2');
      await settleShop(sim, [c2]);
    });
    tearDown(() => sim.close());

    test('same epoch, a position in the log: no reconcile — as always',
        () async {
      await shop.sell(c2, {tea: 1});
      await shop.sell(sim.hub, {tea: 2});
      final result = await sim.sync(c2);
      expect(result.caughtUp, isTrue);
      expect(result.reconciled, isNull);
      expect(await notes(sim.hub, AuditAction.syncReconcile.db), isEmpty);
      // The hello carried the epoch the device knows.
      expect((await c2.identity()).epoch, (await sim.hub.identity()).epoch);
    });

    test('the main device is at epoch + 1: the device reconciles ONCE, then '
        'follows the log again from the head', () async {
      await shop.sell(c2, {tea: 1});
      final epoch = await sim.raiseEpoch();
      expect(await Reconcile.awaited(sim.hub.db), [1]);
      final first = await sim.sync(c2);
      expect(first.caughtUp, isTrue);
      expect(first.reconciled, isNotNull);
      expect(first.reconciled!.mode, Reconcile.modeEpoch);
      // Its sale went up before (its own log, as always); nothing else
      // differed.
      expect(first.reconciled!.changedNothing, isTrue);
      expect((await c2.identity()).epoch, epoch);
      expect(await Reconcile.awaited(sim.hub.db), isEmpty);
      final said = await notes(sim.hub, AuditAction.syncReconcile.db);
      expect(said, hasLength(1));
      expect(said.single['device'], 1);
      expect(said.single['device_name'], 'Counter 2');
      expect(said.single['mode'], Reconcile.modeEpoch);

      final second = await sim.sync(c2);
      expect(second.caughtUp, isTrue);
      expect(second.reconciled, isNull, reason: 'once is enough');
      await settleShop(sim, [c2]);
    });

    test('a counter that had NOT PULLED a change of the main device before the '
        'epoch went up, and changed another column of that row: both changes '
        'stand, and the row is the same everywhere — stamps AND columns '
        '(chaos 105, 114)', () async {
      final mine = (await SimShop.idOf(c2, 'products', tea))!;
      await c2.db.update('products', {'price_minor': 1234},
          where: 'id = ?', whereArgs: [mine]); // not sent yet
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final theirs = (await SimShop.idOf(sim.hub, 'products', tea))!;
      await sim.hub.db.update('products', {'name': 'Green tea'},
          where: 'id = ?', whereArgs: [theirs]); // not pulled by Counter 2
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2]);
      for (final device in [sim.hub, c2]) {
        final row = (await SimShop.row(device, 'products', tea))!;
        expect(row['name'], 'Green tea', reason: device.name);
        expect(row['price_minor'], 1234, reason: device.name);
      }
      await expectSameRows(sim, c2, ['products']);
    });

    /// [device] lost [table] row [uuid] without a trace: deleted with the
    /// sync triggers paused (no tombstone, no line) — as a delete applied
    /// from another log, or before a restore. Its `ON DELETE SET NULL`
    /// links were emptied without a stamp.
    Future<void> loseWithoutTrace(
        SimDevice device, String table, String uuid) async {
      await device.db.transaction((txn) async {
        await txn.update('local_state', {'paused': 1});
        await txn.delete(table,
            where: 'uuid = ?', whereArgs: [SyncSchema.uuidFromText(uuid)]);
        await txn.update('local_state', {'paused': 0});
      });
    }

    test('a row BROUGHT BACK UP by an epoch reconcile: the rows that point at '
        "it on the main device get their emptied link back (chaos 1001)",
        () async {
      final sale = await shop.sell(c2, {tea: 2});
      await settleShop(sim, [c2]);
      await loseWithoutTrace(sim.hub, 'products', tea);
      final items = await sim.hub.db.rawQuery(
          'SELECT product_id FROM invoice_items i JOIN invoices v '
          'ON v.id = i.invoice_id WHERE v.uuid = ?',
          [SyncSchema.uuidFromText(sale.uuid)]);
      expect(items.single['product_id'], isNull);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(await SimShop.row(sim.hub, 'products', tea), isNotNull);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['products', 'invoice_items']);
    });

    test('a row BROUGHT BACK DOWN by an epoch reconcile: the rows that point '
        "at it on the device get their emptied link back (chaos 1014)",
        () async {
      await shop.sell(sim.hub, {tea: 2});
      await settleShop(sim, [c2]);
      await loseWithoutTrace(c2, 'products', tea);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(await SimShop.row(c2, 'products', tea), isNotNull);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['products', 'invoice_items']);
    });

    test('an audit line about a row brought back (a soft link, by '
        'entity_type) names it again — never another row (chaos 1025)',
        () async {
      final sale = await shop.sell(sim.hub, {tea: 1});
      final id = (await SimShop.idOf(sim.hub, 'invoices', sale.uuid))!;
      await AuditRepository(sim.hub.db)
          .log(AuditAction.syncReconcile, entityType: 'invoice', entityId: id);
      await settleShop(sim, [c2]);
      await loseWithoutTrace(c2, 'invoices', sale.uuid);
      // Another sale on the counter meanwhile (an id handed out again
      // must never be taken for the lost one).
      await shop.sell(c2, {tea: 3});
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(await SimShop.row(c2, 'invoices', sale.uuid), isNotNull);
      await settleShop(sim, [c2]);
      await expectSameRows(
          sim, c2, ['invoices', 'invoice_items', 'audit_log']);
    });

    test('a link the database never sets again (a ledger entry\'s sale) is '
        'emptied on the other side instead: the same everywhere (chaos 1038)',
        () async {
      final karim = await shop.customer(sim.hub, 'Karim');
      await settleShop(sim, [c2]);
      final sale = await shop.sell(c2, {tea: 2}, customer: karim, paid: 0);
      await settleShop(sim, [c2]);
      await loseWithoutTrace(sim.hub, 'invoices', sale.uuid);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(await SimShop.row(sim.hub, 'invoices', sale.uuid), isNotNull);
      await settleShop(sim, [c2]);
      await expectSameRows(
          sim, c2, ['invoices', 'invoice_items', 'debt_transactions']);
    });

    /// [device]'s rows of [table] that match [where] lose their [column]
    /// link without a stamp — as `ON DELETE SET NULL` (or a soft link's
    /// trigger) empties it when the row it names is deleted; that row came
    /// back since (a reconcile deletes nothing).
    Future<void> emptyWithoutTrace(SimDevice device, String table,
        String column, String where, List<Object?> args) async {
      await device.db.transaction((txn) async {
        await txn.update('local_state', {'paused': 1});
        await txn.rawUpdate(
            'UPDATE "$table" SET "$column" = NULL WHERE $where', args);
        await txn.update('local_state', {'paused': 0});
      });
    }

    const ofSale = 'invoice_id = (SELECT id FROM invoices WHERE uuid = ?)';

    test('THE SAME STAMPS, A LINK SET ON ONE SIDE ONLY (emptied without a '
        'stamp): the reconcile compares the links by content — the main '
        'device takes the link as a change of its own, and every device '
        'holds it (chaos 1137)', () async {
      final c3 = await sim.join('Counter 3');
      final sale = await shop.sell(c2, {tea: 2});
      await settleShop(sim, [c2, c3]);
      final uuid = SyncSchema.uuidFromText(sale.uuid);
      await emptyWithoutTrace(
          sim.hub, 'invoice_items', 'product_id', ofSale, [uuid]);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2, c3]);
      final items = await sim.hub.db.rawQuery(
          'SELECT product_id FROM invoice_items WHERE $ofSale', [uuid]);
      expect(items.single['product_id'], isNotNull);
      for (final device in [c2, c3]) {
        await expectSameRows(sim, device, ['invoice_items']);
      }
    });

    test('a LEDGER ENTRY whose sale link the main device lost without a '
        'stamp: it cannot be set again — the devices that hold it empty '
        'theirs, the one that reconciles and the others (chaos 5034, '
        '5060)', () async {
      final c3 = await sim.join('Counter 3');
      final karim = await shop.customer(sim.hub, 'Karim');
      await settleShop(sim, [c2, c3]);
      final sale = await shop.sell(c2, {tea: 2}, customer: karim, paid: 0);
      await settleShop(sim, [c2, c3]);
      final uuid = SyncSchema.uuidFromText(sale.uuid);
      await emptyWithoutTrace(
          sim.hub, 'debt_transactions', 'invoice_id', ofSale, [uuid]);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2, c3]);
      for (final device in [c2, c3]) {
        await expectSameRows(sim, device, ['debt_transactions']);
      }
    });

    test('the other way round: the DEVICE lost the link without a stamp — it '
        'takes the main device\'s, an audit line\'s soft link too (chaos '
        '5109)', () async {
      final sale = await shop.sell(sim.hub, {tea: 1});
      final id = (await SimShop.idOf(sim.hub, 'invoices', sale.uuid))!;
      await AuditRepository(sim.hub.db)
          .log(AuditAction.syncReconcile, entityType: 'invoice', entityId: id);
      await settleShop(sim, [c2]);
      final uuid = SyncSchema.uuidFromText(sale.uuid);
      await emptyWithoutTrace(c2, 'invoice_items', 'product_id', ofSale, [uuid]);
      await emptyWithoutTrace(c2, 'audit_log', 'entity_id',
          "entity_type = 'invoice'", const []);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['invoice_items', 'audit_log']);
      final audit = await c2.db.rawQuery(
          "SELECT entity_id FROM audit_log WHERE entity_type = 'invoice'");
      expect(audit.every((r) => r['entity_id'] != null), isTrue);
    });

    for (final own in [false, true]) {
      test('BOTH SIDES MADE THE SAME CHANGE while apart (a codes swap on each): '
        'the same content under other stamps, rows that waited past the '
        "products' DOWN — after the reconcile there is one copy, stamps too "
        '(chaos 1112)'
        '${own ? ' — and the user they waited for had changed their own '
            'record (chaos 30635)' : ''}',
        () async {
      final coffee = await shop.product(sim.hub, 'Coffee');
      await settleShop(sim, [c2]);
      await sim.raiseEpoch();
      // The main device: Tea changed once, Coffee twice (lines after the
      // epoch began).
      Future<void> onMain(String product, List<String> codes) async {
        final id = (await SimShop.idOf(sim.hub, 'products', product))!;
        for (final code in codes) {
          await sim.hub.db.update('products', {'code': code},
              where: 'id = ?', whereArgs: [id]);
        }
      }

      await onMain(tea, ['T1']);
      await onMain(coffee, ['C0', 'C1']);
      // The counter holds the same codes, stamped by itself and later, at
      // the other versions — and no line about them (as the old main
      // device whose own log is gone). They were changed by a user it made
      // while apart: in the reconcile its products WAIT for that user (the
      // users come up after the products — after the products' DOWN).
      final later = DateTime.now()
          .add(const Duration(seconds: 2))
          .toUtc()
          .millisecondsSinceEpoch;
      final away = await c2.db.transaction((txn) async {
        await txn.update('local_state', {'paused': 1});
        final role = (await txn.query('roles', columns: ['id'], limit: 1))
            .first['id'];
        final id = await txn.insert('users', {
          'name': 'Away',
          'role_id': role,
          'uuid': SyncSchema.newUuid(),
          'row_version': 1,
          'updated_at': later,
          'device_id': '1',
        });
        if (own) {
          await txn.update('users', {'updated_by_user_id': id},
              where: 'id = ?', whereArgs: [id]);
        }
        await txn.update('local_state', {'paused': 0});
        return id;
      });
      Future<void> onCounter(String product, String code, int version) =>
          c2.db.transaction((txn) async {
            await txn.update('local_state', {'paused': 1});
            await txn.update(
              'products',
              {
                'code': code,
                'row_version': version,
                'updated_at': later,
                'device_id': '1',
                'updated_by_user_id': away,
              },
              where: 'uuid = ?',
              whereArgs: [SyncSchema.uuidFromText(product)],
            );
            await txn.update('local_state', {'paused': 0});
          });
      await onCounter(tea, 'T1', 3);
      await onCounter(coffee, 'C1', 2);
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['products', 'users']);
      expect(
        (await sim.hub.db.rawQuery('SELECT updated_by_user_id = id AS own '
                "FROM users WHERE name = 'Away'"))
            .single['own'],
        own ? 1 : null,
      );
    });
    }

    test('the main device holds a row NEWER than any line of its log says (it '
        'came from another log: a promote) — a counter\'s change of another '
        "column does not hand the row the counter's stamps (chaos 1172)",
        () async {
      final mine = (await SimShop.idOf(c2, 'products', tea))!;
      await c2.db.update('products', {'price_minor': 1234},
          where: 'id = ? ', whereArgs: [mine]); // not sent yet
      final theirs = (await SimShop.idOf(sim.hub, 'products', tea))!;
      await sim.hub.db.update('products', {'is_favorite': 1},
          where: 'id = ?', whereArgs: [theirs]);
      // No line of THIS log names that change.
      await sim.hub.db.delete('change_log',
          where: 'tbl = ? AND row_uuid = ?',
          whereArgs: [
            SyncSchema.tableNo['products'],
            SyncSchema.uuidFromText(tea),
          ]);
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2]);
      for (final device in [sim.hub, c2]) {
        final row = (await SimShop.row(device, 'products', tea))!;
        expect(row['is_favorite'], 1, reason: device.name);
        expect(row['price_minor'], 1234, reason: device.name);
      }
      await expectSameRows(sim, c2, ['products']);
    });

    test('two codes swapped on a counter before it reconciles: neither row '
        'is called the same while it is not (chaos 22073)', () async {
      final one = await shop.product(sim.hub, 'One', code: 'C1');
      final two = await shop.product(sim.hub, 'Two', code: 'C2');
      await settleShop(sim, [c2]);
      await sim.raiseEpoch();
      for (final (uuid, code) in [(one, null), (two, 'C1'), (one, 'C2')]) {
        await c2.db.update('products', {'code': code},
            where: 'uuid = ?', whereArgs: [SyncSchema.uuidFromText(uuid)]);
      }
      await sim.sync(c2);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['products']);
      // Whatever the main device says about one of them later.
      await sim.hub.db.update('products', {'price_minor': 777},
          where: 'uuid = ?', whereArgs: [SyncSchema.uuidFromText(two)]);
      await settleShop(sim, [c2]);
      await expectSameRows(sim, c2, ['products']);
    });

    for (final again in [false, true]) {
      test('A CLOSED SHIFT IS FINAL (chaos 23019): opened while the counter\'s '
          'clock ran ahead, closed after it was put right, the answer lost '
          '${again ? '— and a reconcile' : ''}', () async {
        Future<void> clock(Duration off) => c2.db.update(
            'local_state', {'clock_offset_ms': off.inMilliseconds});
        await clock(const Duration(hours: 2, minutes: 46));
        final shift = await openShift(c2);
        final uuid = await SimShop.uuidOf(c2.db, 'shifts', shift);
        // The main device takes it, its stamp as "a moment from now"; the
        // counter never hears of that.
        expect((await sim.deliver(c2, await sim.nextBatch(c2))).applied, isTrue);
        expect(await SimShop.row(sim.hub, 'shifts', uuid), isNotNull);
        await clock(Duration.zero);
        await closeShift(c2, shift);
        if (again) await sim.raiseEpoch();
        final result = await sim.sync(c2);
        expect(result.stuck, isEmpty);
        await settleShop(sim, [c2]);
        await expectSameRows(
            sim, c2, ['shifts', 'shift_cash', 'cash_movements']);
        expect((await SimShop.row(sim.hub, 'shifts', uuid))!['closed_at'],
            isNotNull);
        expect(
            await sim.hub.db.query('audit_log',
                where: 'action = ?', whereArgs: [AuditAction.syncConflict.db]),
            isEmpty,
            reason: 'nothing competed: the shift was closed');
      });
    }

    /// The main device voids [sale] with a shift open — and returns the
    /// head of its log before the void.
    Future<int> voidOnMain(String sale) async {
      final head = await SyncRepository(sim.hub.db).head();
      await sim.hub.db.update(
        'invoices',
        {'voided_at': DateTime.now().toUtc().millisecondsSinceEpoch},
        where: 'uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(sale)],
      );
      return head;
    }

    Future<List<Map<String, Object?>>> linesAfter(String sale, int head) =>
        sim.hub.db.rawQuery(
          'SELECT seq FROM change_log WHERE tbl = ? AND row_uuid = ? '
          'AND seq > ?',
          [
            SyncSchema.tableNo['invoices'],
            SyncSchema.uuidFromText(sale),
            head,
          ],
        );

    test('a void is counted as the versions it made, not as its lines — '
        'whichever of its two triggers runs first (chaos 1120)', () async {
      await openShift(sim.hub);
      for (final reinstalled in [false, true]) {
        // SQLite runs the newest trigger first. Made again, the sync
        // triggers are the newest; else the app's own are (a database that
        // comes from schema 14 may have them either way round).
        if (reinstalled) {
          await SyncSchema.installTriggers(sim.hub.db, 'invoices');
        } else {
          final sync = [
            for (final event in ['ai', 'au', 'ad'])
              SyncSchema.triggerName('invoices', event),
          ];
          for (final own in await sim.hub.db.query(
            'sqlite_master',
            where: "type = 'trigger' AND tbl_name = 'invoices' "
                'AND name NOT IN (?, ?, ?)',
            whereArgs: sync,
          )) {
            await sim.hub.db.execute('DROP TRIGGER "${own['name']}"');
            await sim.hub.db.execute(own['sql']! as String);
          }
        }
        final sale = await shop.sell(sim.hub, {tea: 1});
        final before =
            (await SimShop.row(sim.hub, 'invoices', sale.uuid))!['row_version']!
                as int;
        final head = await voidOnMain(sale.uuid);
        final row = (await SimShop.row(sim.hub, 'invoices', sale.uuid))!;
        expect(row['void_shift_id'], isNotNull, reason: 'stamped');
        expect(await linesAfter(sale.uuid, head), hasLength(2));
        final made = (row['row_version']! as int) - before;
        expect(made, reinstalled ? 2 : 1);
        final counted = await ReconcileChanges.count(
          sim.hub.db,
          'invoices',
          [SyncSchema.uuidFromText(sale.uuid)!],
          after: head,
          device: -1,
        );
        expect(counted[sale.uuid], made, reason: 'reinstalled: $reinstalled');
      }
    });

    test('a VOID the main device made after the epoch went up stands when the '
        'counter comes back with the older copy of the sale — stamped later '
        'by a clock that runs ahead (chaos 1120)', () async {
      final sale = await shop.sell(c2, {tea: 3});
      await settleShop(sim, [c2]);
      // The counter's copy of the same version carries a stamp from a
      // clock that ran ahead (in chaos 1120: the old main device's, capped
      // at "five minutes from now" — the stamp the others never got).
      await c2.db.transaction((txn) async {
        await txn.update('local_state', {'paused': 1});
        await txn.update(
          'invoices',
          {
            'updated_at': DateTime.now()
                .add(const Duration(hours: 1))
                .toUtc()
                .millisecondsSinceEpoch,
          },
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
        );
        await txn.update('local_state', {'paused': 0});
      });
      await openShift(sim.hub);
      await sim.raiseEpoch();
      // `trg_invoice_void_stamp` fills the void's shift from inside the
      // statement: two lines of the log, one version.
      final head = await voidOnMain(sale.uuid);
      expect(await linesAfter(sale.uuid, head), hasLength(2));
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      await settleShop(sim, [c2]);
      for (final device in [sim.hub, c2]) {
        final row = (await SimShop.row(device, 'invoices', sale.uuid))!;
        expect(row['voided_at'], isNotNull, reason: device.name);
      }
      await expectSameRows(sim, c2, ['invoices']);
    });

    test('a device that knows a NEWER main device does not talk to this one '
        '— and this one learns it was replaced', () async {
      final mine = await shop.sell(c2, {tea: 1});
      final epoch = (await sim.hub.identity()).epoch;
      await c2.db.update('local_state', {'epoch': epoch + 1});
      final result = await sim.sync(c2);
      expect(result.refused, SyncRefusal.stale);
      expect(result.refusal['epoch'], epoch);
      expect(await Reconcile.replaced(sim.hub.db),
          (epoch: epoch + 1, byDevice: 1));
      // Nothing went either way.
      expect(await SimShop.row(sim.hub, 'invoices', mine.uuid), isNull);
      expect(await SyncOutbox(c2.db).isEmpty, isFalse);
    });

    test('a position this log never had (the database was put back without '
        'the epoch going up) is an epoch reconcile: nothing is deleted on '
        'the strength of it', () async {
      final sale = await shop.sell(sim.hub, {tea: 3});
      await settleShop(sim, [c2]);
      final cursor = await c2.cursor();
      // The main device's log is short again (its last lines gone).
      await sim.hub.db.delete('change_log');
      await sim.hub.db.rawUpdate(
          "UPDATE sqlite_sequence SET seq = 0 WHERE name = 'change_log'");
      await sim.hub.db.delete('invoice_items',
          where: 'invoice_id = ?', whereArgs: [sale.id]);
      await sim.hub.db.update('local_state', {'paused': 1});
      await sim.hub.db.delete('invoices', where: 'id = ?', whereArgs: [sale.id]);
      await sim.hub.db.update('local_state', {'paused': 0});
      expect(await SyncRepository(sim.hub.db).head(), lessThan(cursor + 1));
      await sim.hub.db.delete('counters',
          where: 'name = ?', whereArgs: [SyncRepository.floorCounter]);
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(result.reconciled!.removed, 0);
      // The sale the main device lost came back from the counter.
      expect(await SimShop.row(sim.hub, 'invoices', sale.uuid), isNotNull);
      await settleShop(sim, [c2]);
    });
  });

  // ---- The main device was put back --------------------------------------

  group('the main device was put back from a backup', () {
    late Sim sim;
    late SimShop shop;
    late SimCards cards;
    late SimDevice c2;
    late SimDevice c3;
    late String tea;
    late String karim;

    setUp(() async {
      sim = await Sim.open();
      shop = SimShop(sim);
      cards = SimCards(sim);
      tea = await shop.product(sim.hub, 'Tea', price: 1000);
      karim = await shop.customer(sim.hub, 'Karim');
      c2 = await sim.join('Counter 2');
      c3 = await sim.join('Counter 3');
      await settleShop(sim, [c2, c3]);
    });
    tearDown(() => sim.close());

    test('every sale any device holds comes back; nothing is deleted on a '
        'device; the main device numbers on from the highest number', () async {
      final copy = await backup(sim.hub);
      // After the backup:
      final h1 = await shop.sell(sim.hub, {tea: 1}); // pulled by Counter 2
      await sim.sync(c2);
      final s2 = await shop.sell(c2, {tea: 2});
      await sim.sync(c2); // up, acknowledged
      final s3 = await shop.sell(c3, {tea: 1}, customer: karim, paid: 0);
      await sim.sync(c3); // up, acknowledged; c3 pulls h1 and s2 too
      final lost = await shop.sell(sim.hub, {tea: 5}); // nobody took it
      final s2b = await shop.sell(c2, {tea: 4}); // not sent yet
      final aDay = await _sold(sim.hub);

      await restore(sim.hub, copy);
      for (final sale in [h1, s2, s3, s2b, lost]) {
        expect(await SimShop.row(sim.hub, 'invoices', sale.uuid), isNull);
      }

      final r2 = await sim.sync(c2);
      expect(r2.caughtUp, isTrue, reason: '${r2.stuck}');
      expect(r2.reconciled?.mode, Reconcile.modeEpoch);
      expect(r2.reconciled!.up, greaterThan(0));
      expect(r2.reconciled!.removed, 0);
      await settleShop(sim, [c2, c3]);

      final held = await uuids(sim.hub, 'invoices');
      expect(held, containsAll([h1.uuid, s2.uuid, s3.uuid, s2b.uuid]));
      // Only what no device ever saw is gone.
      expect(held, isNot(contains(lost.uuid)));
      expect((await _sold(sim.hub))['total']! + lost.totalMinor,
          aDay['total']! + s2b.totalMinor);
      expect(await shop.owes(sim.hub, karim), s3.totalMinor);
      await expectSameMoney(sim, [c2, c3]);

      // A DOCUMENT COUNTER NEVER GOES BACK: the main device's next sale
      // takes a number nobody holds.
      final next = await shop.sell(sim.hub, {tea: 1});
      expect(next.invoiceNo, greaterThan(h1.invoiceNo));
      await settleShop(sim, [c2, c3]);

      final said = await notes(sim.hub, AuditAction.syncReconcile.db);
      expect({for (final n in said) n['device']}, {1, 2});
      expect(await Reconcile.awaited(sim.hub.db), isEmpty);
    });

    test('two devices each hold a payment the other lacks: the ledger is '
        'their union, the balance the same everywhere', () async {
      await shop.sell(sim.hub, {tea: 10}, customer: karim, paid: 0);
      await settleShop(sim, [c2, c3]);
      final copy = await backup(sim.hub);
      final p2 = await SimShop.uuidOf(
          c2.db, 'debt_transactions', (await shop.pay(c2, karim, 3000)).id);
      await sim.sync(c2);
      final p3 = await SimShop.uuidOf(
          c3.db, 'debt_transactions', (await shop.pay(c3, karim, 2000)).id);
      // Up and acknowledged — and the connection ends before Counter 3
      // takes Counter 2's payment.
      final r3 = await sim.sync(
        c3,
        cutHubBefore: (m) => m.type == SyncMessageType.rows,
      );
      expect(r3.pushed, greaterThan(0));
      expect(await SyncOutbox(c3.db).isEmpty, isTrue);
      expect(await shop.owes(c3, karim), 10000 - 2000);
      expect(await shop.owes(c2, karim), 10000 - 3000);

      await restore(sim.hub, copy);
      expect(await shop.owes(sim.hub, karim), 10000);
      await settleShop(sim, [c2, c3]);
      for (final device in [sim.hub, c2, c3]) {
        expect(await shop.owes(device, karim), 10000 - 3000 - 2000,
            reason: device.name);
        expect(await uuids(device, 'debt_transactions'),
            containsAll([p2, p3]),
            reason: device.name);
      }
      // Each entry once (written once: insert-if-absent).
      expect(
        (await sim.hub.db.query('debt_transactions')).length,
        3,
      );
    });

    test('a row the main device changed itself since the epoch began is '
        'merged column by column; every other column takes the device\'s',
        () async {
      final copy = await backup(sim.hub);
      final id = (await SimShop.idOf(c2, 'products', tea))!;
      await c2.db.update('products', {'name': 'Green tea'},
          where: 'id = ?', whereArgs: [id]);
      await settleShop(sim, [c2, c3]);
      await restore(sim.hub, copy);
      // The main device changes the price after it was put back.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final hubId = (await SimShop.idOf(sim.hub, 'products', tea))!;
      await sim.hub.db.update('products', {'price_minor': 1500},
          where: 'id = ?', whereArgs: [hubId]);
      await settleShop(sim, [c2, c3]);
      for (final device in [sim.hub, c2, c3]) {
        final row = (await SimShop.row(device, 'products', tea))!;
        expect(row['name'], 'Green tea', reason: device.name);
        expect(row['price_minor'], 1500, reason: device.name);
      }
    });

    test('a shift a counter CLOSED after the backup goes up with its cash — '
        'the main device takes both, nothing waits', () async {
      final shift = await openShift(c2);
      await settleShop(sim, [c2, c3]);
      final copy = await backup(sim.hub); // the shift open
      await closeShift(c2, shift);
      await settleShop(sim, [c2, c3]);
      await restore(sim.hub, copy);
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(
        await sim.hub.db.query('sync_state',
            where: 'key LIKE ?', whereArgs: ['${Reconcile.waitPrefix}%']),
        isEmpty,
      );
      await settleShop(sim, [c2, c3]);
      for (final device in [c2, c3]) {
        await expectSameRows(
            sim, device, ['shifts', 'shift_cash', 'cash_movements']);
      }
      final closed = await SimShop.row(
          sim.hub, 'shifts', await SimShop.uuidOf(c2.db, 'shifts', shift));
      expect(closed!['closed_at'], isNotNull);
    });

    /// Counter 2's payment, its stamp [ahead] in the future (a wrong
    /// clock); its uuid.
    Future<String> skewedPayment({Duration ahead = const Duration(hours: 1)})
        async {
      final id = (await shop.pay(c2, karim, 500)).id;
      await c2.db.update('local_state', {'paused': 1});
      await c2.db.rawUpdate(
          'UPDATE debt_transactions SET updated_at = updated_at + ? '
          'WHERE id = ?',
          [ahead.inMilliseconds, id]);
      await c2.db.update('local_state', {'paused': 0});
      return SimShop.uuidOf(c2.db, 'debt_transactions', id);
    }

    test('a ledger entry whose STAMP differs (the main device took a wrong '
        "clock's stamp as \"a moment from now\", the device had not pulled "
        'that yet) is the same everywhere after the reconcile (chaos 111)',
        () async {
      final paid = await skewedPayment();
      await settleShop(sim, [c2, c3]);
      expect((await SimShop.row(c2, 'debt_transactions', paid))!['updated_at'],
          (await SimShop.row(sim.hub, 'debt_transactions', paid))!['updated_at']);
      // The line that would have told Counter 2 never reached it: its
      // position stopped meaning anything first.
      await c2.db.update('local_state', {'paused': 1});
      await c2.db.rawUpdate(
          'UPDATE debt_transactions SET updated_at = updated_at + 3600000 '
          'WHERE uuid = ?',
          [SyncSchema.uuidFromText(paid)]);
      await c2.db.update('local_state', {'paused': 0});
      await sim.raiseEpoch();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeEpoch);
      expect(result.reconciled!.down, greaterThan(0));
      await settleShop(sim, [c2, c3]);
      for (final device in [c2, c3]) {
        await expectSameRows(sim, device, ['debt_transactions']);
      }
    });

    test('a ledger entry the main device got ANOTHER WAY (a reconcile) '
        "before the device's own line: when that line comes, the device is "
        "sent the main device's stamps", () async {
      final paid = await skewedPayment();
      // The row reaches the main device as a reconcile carries it (its
      // stamp from the future taken as "a moment from now"); Counter 2's
      // own line is still unsent.
      final rows = await SyncReader.rowsOf(c2.db, [
        {
          'tbl': SyncSchema.tableNo['debt_transactions'],
          'row_uuid': SyncSchema.uuidFromText(paid),
          'op': SyncSchema.opInsert,
        },
      ], {});
      final taken = await SyncReceiver(sim.hub.db).reconcile(
        (await c2.identity()).deviceNo,
        rows.values.toList(),
        guard: ReconcileGuard(),
        waitPrefix: Reconcile.waitKeyPrefix((await c2.identity()).deviceNo),
      );
      expect(taken.written, 1);
      expect(
          (await SimShop.row(sim.hub, 'debt_transactions', paid))!['updated_at'],
          isNot((await SimShop.row(c2, 'debt_transactions', paid))!['updated_at']));
      await settleShop(sim, [c2, c3]);
      for (final device in [c2, c3]) {
        await expectSameRows(sim, device, ['debt_transactions']);
      }
    });

    test('card codes: the statuses are united, a readable code is never '
        'replaced, a card sold twice is said once — and the two laws hold',
        () async {
      final card = await cards.product('Net 10');
      // Three cards on each counter; the rest the main device sells.
      await SettingsRepository(sim.hub.db).setInt(SettingsKeys.codeLeaseSize, 3);
      await cards.load(card, 12);
      await settleShop(sim, [c2, c3]);
      await settleShop(sim, [c2, c3]); // the secrets of their blocks
      final ciphers = {
        for (final row in await sim.hub.db.query('voucher_codes'))
          SyncSchema.uuidText(row['uuid']): row['code_cipher'],
      };
      final copy = await backup(sim.hub);
      // After the backup: Counter 2 sells one of its own (up), the main
      // device sells one of its own (Counter 3 pulls it), more cards are
      // loaded (the devices take them as rows).
      final soldOn2 = await cards.sell(c2, card);
      await sim.sync(c2);
      final soldOnHub = await cards.sell(sim.hub, card);
      await cards.load(card, 3);
      await settleShop(sim, [c2, c3]);

      await restore(sim.hub, copy);
      expect((await sim.hub.db.query('voucher_codes')).length, 12);
      // Put back, the main device sells the card it had sold before —
      // nothing on it says it is gone (that is what the card guard of a
      // restored main device is for; here the engine must catch it).
      final again = await cards.trySell(sim.hub, card);
      expect(again, 1);
      await settleShop(sim, [c2, c3]);

      expect((await sim.hub.db.query('voucher_codes')).length, 15);
      // The codes it had are still its own ciphertext.
      for (final row in await sim.hub.db.query('voucher_codes')) {
        final uuid = SyncSchema.uuidText(row['uuid']);
        if (ciphers.containsKey(uuid)) {
          expect(row['code_cipher'], ciphers[uuid], reason: uuid);
        }
      }
      // Counter 2's sale is on the books.
      expect(await cards.soldOnTheBooks(), containsAll(soldOn2));
      expect(await cards.soldOnTheBooks(), containsAll(soldOnHub));
      // The card sold twice — by the main device before and after it was
      // put back — is on the review list, once.
      final twice = await notes(sim.hub, AuditAction.codeSoldTwice.db);
      expect(twice, hasLength(lessThanOrEqualTo(1)));
      await cards.expectOneOwner([sim.hub, c2, c3]);
      // (The double sale was real — the guard of a restored main device
      // is what prevents it in the app.)
      if (cards.handedOut.values.every((sales) => sales.length < 2)) {
        cards.expectNeverTwice();
      } else {
        expect(twice, hasLength(1));
      }
    });

    test('Q: a row the main device lost is not removed on any device in an '
        'epoch reconcile — it comes back', () async {
      final copy = await backup(sim.hub);
      final late = await shop.product(sim.hub, 'Coffee');
      await settleShop(sim, [c2, c3]);
      await restore(sim.hub, copy);
      expect(await SimShop.row(sim.hub, 'products', late), isNull);
      await settleShop(sim, [c2, c3]);
      for (final device in [sim.hub, c2, c3]) {
        expect(await SimShop.row(device, 'products', late), isNotNull,
            reason: device.name);
      }
    });
  });

  // ---- Same epoch: behind the log ----------------------------------------

  group('the device was away longer than the log is kept (same epoch)', () {
    late Sim sim;
    late SimShop shop;
    late SimDevice c2;
    late String tea;

    setUp(() async {
      sim = await Sim.open();
      shop = SimShop(sim);
      tea = await shop.product(sim.hub, 'Tea');
      c2 = await sim.join('Counter 2');
      await settleShop(sim, [c2]);
    });
    tearDown(() => sim.close());

    /// The main device cut its log past every position (it does so for a
    /// device that was away longer than the log is kept).
    Future<void> cutTheLog() async {
      final head = await SyncRepository(sim.hub.db).head();
      await sim.hub.db.delete('change_log');
      await sim.hub.db.delete('deleted_rows');
      await sim.hub.db.rawInsert(
        'INSERT OR REPLACE INTO counters (name, value) VALUES (?, ?)',
        [SyncRepository.floorCounter, head],
      );
    }

    test('it reconciles instead of "join again": its own work goes up first, '
        'what the main device no longer has goes, nothing unsent is touched',
        () async {
      final gone = await shop.product(sim.hub, 'Old stock');
      await settleShop(sim, [c2]);
      // Away: the main device works on…
      final goneId = (await SimShop.idOf(sim.hub, 'products', gone))!;
      await sim.hub.db.delete('products', where: 'id = ?', whereArgs: [goneId]);
      final fresh = await shop.product(sim.hub, 'New stock');
      await shop.sell(sim.hub, {tea: 2});
      // … and so does the counter.
      final mine = await shop.sell(c2, {tea: 1});
      await cutTheLog();

      final result = await sim.sync(c2);
      expect(result.refused, isNull);
      expect(result.caughtUp, isTrue, reason: '${result.stuck}');
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(result.reconciled!.removed, 1);
      expect(await SimShop.row(c2, 'products', gone), isNull);
      expect(await SimShop.row(c2, 'products', fresh), isNotNull);
      expect(await SimShop.row(sim.hub, 'invoices', mine.uuid), isNotNull);
      expect(await SyncStore(c2.db).readString(SyncStore.problem), isNull);
      await settleShop(sim, [c2]);
      await expectSameMoney(sim, [c2]);
      final said = await notes(sim.hub, AuditAction.syncReconcile.db);
      expect(said.single['mode'], Reconcile.modeSame);
      expect(said.single['removed'], 1);
    });

    test('"check everything against the main device" — asked for on the '
        'counter — puts right what differs, and nothing else', () async {
      // A row that differs without any line saying so (a fault, a bug, a
      // disk): the main device's price is not the counter's. The compare
      // sees a row's STAMPS (version, time, device), not its content: the
      // row that went wrong carries another stamp — a content change under
      // the same stamp is not seen (documented in reconcile.dart).
      final id = (await SimShop.idOf(c2, 'products', tea))!;
      await c2.db.update('local_state', {'paused': 1});
      await c2.db.rawUpdate(
          'UPDATE products SET price_minor = 1, updated_at = updated_at - 1000 '
          'WHERE id = ?',
          [id]);
      await c2.db.update('local_state', {'paused': 0});
      expect((await sim.sync(c2)).reconciled, isNull);
      expect((await SimShop.row(c2, 'products', tea))!['price_minor'], 1);
      final result = await sim.sync(c2, check: true);
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(result.reconciled!.down, 1);
      expect(result.reconciled!.up, 0);
      expect((await SimShop.row(c2, 'products', tea))!['price_minor'], 1000);
      await settleShop(sim, [c2]);
    });

    test('a shift the main device CLOSED while the counter was away comes '
        'down with its cash — nothing waits for ever (chaos 104)', () async {
      final shift = await openShift(sim.hub);
      await settleShop(sim, [c2]); // the counter holds it open
      await closeShift(sim.hub, shift);
      await cutTheLog();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(result.caughtUp, isTrue);
      expect(result.waiting, 0, reason: '${result.stuck}');
      expect(await SyncStore(c2.db).pending(), isEmpty);
      await expectSameRows(sim, c2, ['shifts', 'shift_cash', 'cash_movements']);
    });

    test('a row the main device DELETED while the counter was away (its '
        'tombstone tidied away with the log) does not come back with the '
        "counter's later change to it — the push before the reconcile",
        () async {
      final friend = await shop.customer(sim.hub, 'Old friend');
      await settleShop(sim, [c2]);
      // The counter changes it (a change, not a make: the main device had
      // the row) and has not sent that yet…
      final mine = (await SimShop.idOf(c2, 'customers', friend))!;
      await c2.db.update('customers', {'phone': '0999'},
          where: 'id = ?', whereArgs: [mine]);
      // … while the main device deletes it, long ago.
      final theirs = (await SimShop.idOf(sim.hub, 'customers', friend))!;
      await sim.hub.db
          .delete('customers', where: 'id = ?', whereArgs: [theirs]);
      await cutTheLog();
      expect(await sim.hub.db.query('deleted_rows'), isEmpty);

      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(await SimShop.row(sim.hub, 'customers', friend), isNull);
      expect(await SimShop.row(c2, 'customers', friend), isNull);
      await settleShop(sim, [c2]);
      expect(await SimShop.row(sim.hub, 'customers', friend), isNull);
      expect(await SimShop.row(c2, 'customers', friend), isNull);
    });

    test("a counter's row the main device NEVER had (made there, not sent) "
        'goes up as always, behind the floor too', () async {
      final made = await shop.customer(c2, 'New face');
      await shop.sell(sim.hub, {tea: 1});
      await cutTheLog();
      final result = await sim.sync(c2);
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(await SimShop.row(sim.hub, 'customers', made), isNotNull);
      expect(await SimShop.row(c2, 'customers', made), isNotNull);
    });

    test('a sale made on either side WHILE the two compare is neither lost '
        'nor removed', () async {
      await shop.sell(c2, {tea: 1});
      // The main device moved on too (a device whose position IS the floor
      // is not behind).
      await shop.sell(sim.hub, {tea: 1});
      await cutTheLog();
      final made = <SimSale>[];
      var steps = 0;
      // The sales run WHILE the reconcile does (not awaited by it), one
      // after another.
      Future<void> selling = Future.value();
      final result = await sim.sync(
        c2,
        // At every 9th answer of the main device, a sale on each side — the
        // counter's sale is in no list the main device has.
        cutHubBefore: (m) {
          if (m.type == SyncMessageType.reconAnswer && steps++ % 9 == 0) {
            selling = selling.then((_) async {
              made.add(await shop.sell(c2, {tea: 1}));
              made.add(await shop.sell(sim.hub, {tea: 2}));
            });
          }
          return false;
        },
      );
      await selling;
      expect(result.reconciled?.mode, Reconcile.modeSame);
      expect(made, isNotEmpty);
      await settleShop(sim, [c2]);
      for (final sale in made) {
        expect(await SimShop.row(sim.hub, 'invoices', sale.uuid), isNotNull);
        expect(await SimShop.row(c2, 'invoices', sale.uuid), isNotNull);
      }
      await expectSameMoney(sim, [c2]);
    });
  });

  // ---- A cut anywhere ----------------------------------------------------

  group('a reconcile cut at ANY message starts again and ends the same', () {
    /// A main device put back from a backup; Counter 2 holds sales, a
    /// payment and the main device's own sale it lost.
    Future<(Sim, SimShop, SimDevice, Set<String>)> story() async {
      final sim = await Sim.open();
      final shop = SimShop(sim);
      final tea = await shop.product(sim.hub, 'Tea');
      final karim = await shop.customer(sim.hub, 'Karim');
      final c2 = await sim.join('Counter 2');
      c2.pushLimit = 2;
      await settleShop(sim, [c2]);
      final copy = await backup(sim.hub);
      final want = <String>{};
      want.add((await shop.sell(sim.hub, {tea: 1})).uuid);
      want.add((await shop.sell(c2, {tea: 2}, customer: karim, paid: 0)).uuid);
      await shop.pay(c2, karim, 500);
      await shop.product(c2, 'Biscuits');
      await settleShop(sim, [c2]);
      want.add((await shop.sell(c2, {tea: 3})).uuid); // not sent
      await restore(sim.hub, copy);
      return (sim, shop, c2, want);
    }

    Future<void> ending(Sim sim, SimShop shop, SimDevice c2, Set<String> want,
        String when) async {
      await settleShop(sim, [c2], when: when);
      expect(await uuids(sim.hub, 'invoices'), containsAll(want), reason: when);
      await expectSameMoney(sim, [c2]);
      expect((await c2.identity()).epoch, (await sim.hub.identity()).epoch);
      expect(await Reconcile.awaited(sim.hub.db), isEmpty, reason: when);
      expect(
        await sim.hub.db.query('sync_state',
            where: 'key LIKE ?', whereArgs: ['${Reconcile.waitPrefix}%']),
        isEmpty,
        reason: when,
      );
    }

    test('measured: how many questions a reconcile takes', () async {
      final (sim, shop, c2, want) = await story();
      addTearDown(sim.close);
      final result = await sim.sync(c2);
      expect(result.reconciled, isNotNull);
      _questions = result.reconciled!.steps;
      expect(_questions, greaterThan(SyncSchema.tables.length));
      await ending(sim, shop, c2, want, 'uncut');
    });

    test('the ANSWER lost (the main device did the step), at every step',
        () async {
      expect(_questions, greaterThan(0), reason: 'measured first');
      for (var cut = 1; cut <= _questions; cut++) {
        final (sim, shop, c2, want) = await story();
        try {
          var answers = 0;
          final first = await sim.sync(
            c2,
            cutHubBefore: (m) =>
                m.type == SyncMessageType.reconAnswer && ++answers == cut,
          );
          expect(first.cut, isTrue, reason: 'cut at $cut');
          expect(first.reconciled, isNull, reason: 'cut at $cut');
          await ending(sim, shop, c2, want, 'answer $cut lost');
        } finally {
          await sim.close();
        }
      }
    }, timeout: const Timeout(Duration(minutes: 20)));

    test('the QUESTION cut (the main device never had it), at every step',
        () async {
      expect(_questions, greaterThan(0), reason: 'measured first');
      for (var cut = 1; cut <= _questions; cut++) {
        final (sim, shop, c2, want) = await story();
        try {
          var asked = 0;
          final first = await sim.sync(
            c2,
            cutClientBefore: (m) =>
                m.type == SyncMessageType.recon && ++asked == cut,
          );
          expect(first.cut, isTrue, reason: 'cut at $cut');
          expect(first.reconciled, isNull, reason: 'cut at $cut');
          await ending(sim, shop, c2, want, 'question $cut cut');
        } finally {
          await sim.close();
        }
      }
    }, timeout: const Timeout(Duration(minutes: 20)));
  });

  // ---- How long, how much --------------------------------------------------

  group('measured at 50,000 invoices (SOUQI_PERF=1)', () {
    test('nothing differs; 1% differs', tags: 'slow', () async {
      final sim = await Sim.open();
      addTearDown(sim.close);
      final shop = SimShop(sim);
      final tea = await shop.product(sim.hub, 'Tea');
      const n = 50000;
      await _manyInvoices(sim.hub, tea, n);
      final c2 = await sim.join('Counter 2');
      await settleShop(sim, [c2]);

      Future<(Duration, int, ReconcileResult)> once(String what) async {
        var bytes = 0;
        final clock = Stopwatch()..start();
        final result = await sim.sync(
          c2,
          cutHubBefore: (m) {
            bytes += m.payload.length;
            return false;
          },
          cutClientBefore: (m) {
            bytes += m.payload.length;
            return false;
          },
        );
        clock.stop();
        expect(result.caughtUp, isTrue, reason: what);
        // ignore: avoid_print
        print('RECONCILE $what: ${clock.elapsedMilliseconds} ms, '
            '${(bytes / 1024).round()} KB, ${result.reconciled!.steps} '
            'questions, up ${result.reconciled!.up}, '
            'down ${result.reconciled!.down}');
        return (clock.elapsed, bytes, result.reconciled!);
      }

      await sim.raiseEpoch();
      final same = await once('nothing differs');
      expect(same.$3.changedNothing, isTrue);

      // 1% of the invoices differ: the counter holds a newer state of
      // 250 (no line says so) and the main device lacks 250.
      await c2.db.update('local_state', {'paused': 1});
      await c2.db.rawUpdate(
        'UPDATE invoices SET row_version = row_version + 1, customer_name = ? '
        'WHERE id % 200 = 0',
        ['checked'],
      );
      await c2.db.update('local_state', {'paused': 0});
      await sim.hub.db.update('local_state', {'paused': 1});
      final victims = await sim.hub.db.rawQuery(
          'SELECT id FROM invoices WHERE id % 200 = 100');
      for (final row in victims) {
        await sim.hub.db.delete('invoice_items',
            where: 'invoice_id = ?', whereArgs: [row['id']]);
      }
      await sim.hub.db.rawDelete('DELETE FROM invoices WHERE id % 200 = 100');
      await sim.hub.db.update('local_state', {'paused': 0});
      await sim.raiseEpoch();
      final some = await once('1% differs');
      expect(some.$3.up, greaterThanOrEqualTo(n ~/ 100));
      await settleShop(sim, [c2]);
    }, skip: Platform.environment['SOUQI_PERF'] == null
        ? 'set SOUQI_PERF=1 to measure'
        : false,
        timeout: const Timeout(Duration(minutes: 30)));
  });
}

/// How many questions the story's reconcile takes (measured by the first
/// test of its group).
int _questions = 0;

Future<Map<String, int>> _sold(SimDevice device) async {
  final row = (await device.db.rawQuery(
    'SELECT COUNT(*) AS n, COALESCE(SUM(total_minor), 0) AS total '
    'FROM invoices WHERE voided_at IS NULL',
  ))
      .first;
  return {'n': row['n']! as int, 'total': row['total']! as int};
}

/// [n] cash invoices of one line each, written straight into the main
/// device's database (the triggers stamp and log them as the app would).
Future<void> _manyInvoices(SimDevice hub, String product, int n) async {
  final productId = (await SimShop.idOf(hub, 'products', product))!;
  final start = DateTime.utc(2026).millisecondsSinceEpoch;
  for (var at = 0; at < n; at += 1000) {
    await hub.db.transaction((txn) async {
      for (var i = at; i < at + 1000 && i < n; i++) {
        final invoice = await insertInvoice(
          txn,
          invoiceNo: i + 1,
          createdAt: DateTime.fromMillisecondsSinceEpoch(start + i * 60000,
              isUtc: true),
        );
        await insertInvoiceItem(txn, invoiceId: invoice, productId: productId);
      }
    });
  }
  await hub.db.update('counters', {'value': n},
      where: 'name = ?', whereArgs: [CounterRepository.invoiceNo]);
}
