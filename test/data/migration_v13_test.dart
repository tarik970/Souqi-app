import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v14.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/archive_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'v13_test_kit.dart';

/// v12 → v13 (app 1.3.0: users, permissions, shifts, the sync groundwork).
///
/// THE PROMISE OF THIS MIGRATION: nothing that exists changes. Every row
/// keeps every value; it gains a uuid, a device and version 1.
///
/// The app of today does not stop at 13: a version-12 shop is taken to the
/// current schema in one go, and what these tests see is what such a shop
/// has afterwards — the ids in the form version 14 gave them (16 bytes;
/// the device as its NUMBER, '0'), the change log empty. The 13 → 14 step
/// on its own is in migration_v14_test.dart.
void main() {
  setUpAll(sqfliteFfiInit);

  // (By rowid — or by key, for the tables schema 14 keeps WITHOUT ROWID.)
  Future<Map<String, List<Map<String, Object?>>>> dump(Database db) =>
      dumpDatabase(db);

  Future<String> pathOf(String name) async {
    final dir = await databaseFactoryFfi.getDatabasesPath();
    final path = '$dir/$name';
    await databaseFactoryFfi.deleteDatabase(path);
    return path;
  }

  /// A shop of release 1.2.0 with a bit of EVERYTHING the app can hold.
  /// Written with plain inserts wherever today's repositories would reach
  /// for something version 12 does not have (a counter's block, the device
  /// row).
  Future<void> populate(Database old) async {
    // -- Catalogue: a unit, products with a cost, a level price, a package
    // with its level price.
    final kg = await insertUnit(old);
    final tea = await insertProduct(old, name: 'Tea', unitId: kg, code: '11');
    final sugar = await insertProduct(old, name: 'Sugar', unitId: kg);
    final card = await insertProduct(old,
        name: 'Card 10', kind: 'SERVICE', soldFromCodeStock: 1);
    await old.update(
      'products',
      {
        'tax_rate_bp': 2000,
        'price_minor': 8500,
        'cost_minor': 6000,
        'cost_currency_code': 'SYP',
        'barcode': '5901234123457',
      },
      where: 'id = ?',
      whereArgs: [tea],
    );
    final carton = await old.insert('units', {
      'name_ar': 'كرتونة',
      'name_en': 'carton',
      'is_preset': 0,
      'is_active': 1,
      'sort_order': 60,
    });
    await old.insert('product_level_prices',
        {'product_id': tea, 'level_id': 2, 'price_minor': 8000});
    final package = await old.insert('product_packages', {
      'product_id': tea,
      'unit_id': carton,
      'factor_thousandths': 12000,
      'barcode': '4006381333931',
      'round_price': 0,
      'sort_order': 0,
      'cost_minor': 70000,
      'created_at': 1700000000000,
    });
    await old.insert('package_level_prices',
        {'package_id': package, 'level_id': 2, 'price_minor': 90000});

    // -- Customers: an account, special prices (base unit and package).
    final ibrahim = await insertCustomer(old, name: 'Ibrahim');
    final sara = await insertCustomer(old, name: 'Sara');
    await old.insert('customer_accounts', {
      'customer_id': ibrahim,
      'account_number': 'A-77',
      'account_number_norm': 'a77',
      'default_product_id': card,
      'renewal_days': 30,
      'next_due_at': 1790000000000,
      'created_at': 1700000000000,
    });
    await old.insert('customer_prices', {
      'customer_id': ibrahim,
      'product_id': tea,
      'package_id': 0,
      'price_minor': 8200,
      'updated_at': 1700000000001,
    });
    await old.insert('customer_prices', {
      'customer_id': sara,
      'product_id': tea,
      'package_id': package,
      'price_minor': 88000,
      'updated_at': 1700000000002,
    });

    // -- Settings and the shop's PIN.
    final settings = SettingsRepository(old);
    await settings.setString('shop_name', 'Al-Baraka');
    await PinRepository(settings).set('1234');

    // -- Invoices: a cash sale with tax, a card sale, a voided one, a credit
    // sale.
    final first = await insertInvoice(old,
        invoiceNo: 1,
        subtotalMinor: 21250,
        customerName: 'Ibrahim',
        createdAt: DateTime.utc(2026, 3, 1, 9));
    await old.update(
      'invoices',
      {'tax_mode': 'INCLUDED', 'tax_minor': 3542, 'tax_base_minor': 3542},
      where: 'id = ?',
      whereArgs: [first],
    );
    final teaLine = await insertInvoiceItem(old,
        invoiceId: first,
        productId: tea,
        name: 'Tea',
        qtyThousandths: 2500,
        unitPriceMinor: 8500);
    final second = await insertInvoice(old,
        invoiceNo: 2, createdAt: DateTime.utc(2026, 3, 2, 9));
    await insertInvoiceItem(old,
        invoiceId: second, productId: sugar, name: 'Sugar');
    final cardLine = await insertInvoiceItem(old,
        invoiceId: second, productId: card, name: 'Card 10', sortOrder: 1);
    final voided = await insertInvoice(old,
        invoiceNo: 3, createdAt: DateTime.utc(2026, 3, 3, 9));
    await insertInvoiceItem(old,
        invoiceId: voided, productId: sugar, name: 'Sugar');
    await old.update(
      'invoices',
      {'voided_at': 1772600000000, 'void_reason': 'wrong customer'},
      where: 'id = ?',
      whereArgs: [voided],
    );
    final credit = await insertInvoice(old,
        invoiceNo: 4,
        subtotalMinor: 5000,
        customerName: 'Sara',
        createdAt: DateTime.utc(2026, 3, 4, 9));
    await insertInvoiceItem(old,
        invoiceId: credit,
        productId: sugar,
        name: 'Sugar',
        qtyThousandths: 5000);

    // -- Card codes: a batch, one sold, one in stock.
    final batch = await insertVoucherBatch(old, productId: card);
    final sold = await insertVoucherCode(old,
        productId: card, batchId: batch, codeHash: 'h-1');
    await old.update(
      'voucher_codes',
      {
        'status': 'SOLD',
        'invoice_id': second,
        'invoice_item_id': cardLine,
        'sold_at': 1772400000000,
        'sold_price_base_minor': 1000,
        'sold_cost_base_minor': 700,
      },
      where: 'id = ?',
      whereArgs: [sold],
    );
    await insertVoucherCode(old,
        productId: card, batchId: batch, codeHash: 'h-2');

    // -- A return document with its line.
    final returned = await old.insert('invoice_returns', {
      'return_no': 1,
      'invoice_id': first,
      'invoice_no': 1,
      'created_at': 1772500000000,
      'currency_code': 'SYP',
      'base_currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'refund_minor': 8500,
      'refund_base_minor': 8500,
      'refund_method': 'CASH',
      'cash_minor': 8500,
      'customer_name': 'Ibrahim',
      'customer_name_norm': 'ibrahim',
    });
    await old.insert('invoice_return_items', {
      'return_id': returned,
      'invoice_item_id': teaLine,
      'product_id': tea,
      'product_name': 'Tea',
      'product_name_norm': 'tea',
      'kind': 'GOODS',
      'unit_name': 'kg',
      'qty_thousandths': 1000,
      'gross_minor': 8500,
      'refund_minor': 8500,
    });

    // -- The ledger: a debt from a sale, a payment with a receipt, a second
    // payment and its reversal, a manual debt, a return entry.
    Future<int> entry(Map<String, Object?> row) =>
        old.insert('debt_transactions', {
          'customer_id': sara,
          'created_at': 1772700000000,
          'recorded_at': 1772700000000,
          ...row,
        });
    await entry({
      'type': 'DEBT',
      'direction': 1,
      'amount_base_minor': 5000,
      'invoice_id': credit,
      'invoice_no': 4,
      'due_at': 1775000000000,
    });
    await entry({
      'type': 'PAYMENT',
      'direction': -1,
      'amount_base_minor': 2000,
      'payment_method': 'CASH',
      'receipt_no': 1,
      'balance_before_base_minor': 5000,
    });
    final mistaken = await entry({
      'type': 'PAYMENT',
      'direction': -1,
      'amount_base_minor': 1500,
      'orig_amount_minor': 100,
      'orig_currency_code': 'USD',
      'orig_rate_num': 15,
      'orig_rate_den': 1,
      'payment_method': 'TRANSFER',
      'receipt_no': 2,
      'balance_before_base_minor': 3000,
    });
    await entry({
      'type': 'REVERSAL',
      'direction': 1,
      'amount_base_minor': 1500,
      'reverses_id': mistaken,
      'note': 'typed twice',
    });
    await entry({
      'customer_id': ibrahim,
      'type': 'MANUAL_DEBT',
      'direction': 1,
      'amount_base_minor': 9000,
      'note': 'old notebook',
    });
    await entry({
      'customer_id': ibrahim,
      'type': 'RETURN',
      'direction': -1,
      'amount_base_minor': 500,
      'return_id': returned,
      'return_no': 1,
      'invoice_id': first,
      'invoice_no': 1,
    });

    // -- Expenses: one of each kind.
    final recurring = await old.insert('recurring_expenses', {
      'category_id': 1,
      'amount_minor': 250000,
      'currency_code': 'SYP',
      'day_of_month': 1,
      'start_month': '2026-01',
      'created_at': 1767225600000,
    });
    await old.insert('expenses', {
      'category_id': 1,
      'amount_minor': 250000,
      'currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'amount_base_minor': 250000,
      'spent_at': 1772323200000,
      'recurring_id': recurring,
      'recurring_month': '2026-03',
      'created_at': 1772323200001,
      'updated_at': 1772323200002,
    });
    await old.insert('expenses', {
      'category_id': 4,
      'amount_minor': 3000,
      'currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'amount_base_minor': 3000,
      'spent_at': 1772400000000,
      'note': 'taxi',
      'from_drawer': 1,
      'created_at': 1772400000001,
      'updated_at': 1772400000001,
    });

    // -- An archived year with two of its days.
    final run = await old.insert('archive_runs', {
      'created_at': 1767300000000,
      'range_from': 1735689600000,
      'range_to': 1767225600000,
      'label': '2025',
      'invoice_count': 7,
      'return_count': 1,
      'total_base_minor': 91000,
      'file_name': 'souqi-archive-2025.souqiarchive',
      'completed_at': 1767300005000,
    });
    for (final day in [1735689600000, 1735776000000]) {
      await old.insert('archived_days', {
        'archive_id': run,
        'day_start': day,
        'invoice_count': 3,
        'total_base_minor': 40000,
        'covered_net_base_minor': 30000,
        'cogs_base_minor': 21000,
      });
    }

    // -- The undo records of a bulk price change and a bulk cost change.
    final priceChange = await old.insert('price_changes', {
      'created_at': 1772000000000,
      'percent_bp': 500,
      'rounding_step': 100,
      'scope': 'ALL',
      'product_count': 1,
    });
    await old.insert('price_change_items', {
      'change_id': priceChange,
      'product_id': sugar,
      'package_id': 0,
      'currency_code': 'SYP',
      'old_price_minor': 950,
      'new_price_minor': 1000,
    });
    final costChange = await old.insert('cost_changes', {
      'created_at': 1772000000001,
      'percent_bp': -300,
      'rounding_step': 1,
      'scope': 'SELECTED',
      'product_count': 1,
    });
    await old.insert('cost_change_items', {
      'change_id': costChange,
      'product_id': tea,
      'package_id': 0,
      'currency_code': 'SYP',
      'old_cost_minor': 6200,
      'new_cost_minor': 6000,
    });

    // -- The audit log and the counters.
    // (As version 12 wrote it: today's repository also fills the columns of
    // version 16.)
    await old.insert('audit_log', {
      'created_at': 1700000000100,
      'action': AuditAction.values.first.db,
      'entity_type': 'invoice',
      'entity_id': voided,
      'details': '{"no":3}',
    });
    await old.insert('audit_log', {
      'created_at': 1700000000101,
      'action': AuditAction.linkRepair.db,
      'details': '{"x":"y"}',
    });
    await old.update('counters', {'value': 4},
        where: 'name = ?', whereArgs: ['invoice_no']);
    await old.insert('counters', {'name': 'receipt_no', 'value': 2});
    await old.insert('counters', {'name': 'return_no', 'value': 1});
  }

  group('v12 → v13 (users, permissions, shifts, the sync groundwork)', () {
    test('a populated version-12 database upgrades without changing a value: '
        'every row gets a uuid of its own, this device and version 1 — and '
        'nothing else', () async {
      final path = await pathOf('souqi_migration_v12_test.db');
      final old = await openAtVersion(path, 12);
      await populate(old);
      final before = await dump(old);
      // What the app says about the old rows, before.
      final balanceSara = await DebtRepository(old).balanceOf(2);
      final balanceIbrahim = await DebtRepository(old).balanceOf(1);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);

      final after = await dump(db);
      dropSchema14Notes(after);
      dropSchema15(after);
      expect(
        after.keys.toSet(),
        {...before.keys, ...v13NewTables, ...v14NewTables},
      );

      // THIS DEVICE: one row, unnamed, no prefix, nobody signed in — an
      // install id of its own, and device 0 of a shop of one.
      final state = after['local_state']!.single;
      expect(SyncRepository.isInstallId(state['device_id'] as String?), isTrue);
      expect(state['device_no'], 0);
      expect(state['role'], 'S');
      const deviceId = '0';
      expect(state['id'], 1);
      expect(state['device_name'], '');
      expect(state['number_prefix'], '');
      expect(state['user_id'], isNull);
      expect(state['paused'], 0);

      // EVERY TABLE HAS EVERY ROW IT HAD, AND EVERY COLUMN HOLDS WHAT IT
      // HELD — byte for byte (the card codes' cipher is a blob).
      var compared = 0;
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (var i = 0; i < rows.length; i++) {
          final now = after[table]![i];
          // The columns: what there was, then exactly what version 13 adds.
          expect(
            now.keys.toList(),
            [...rows[i].keys, ...?v13AddedColumns[table]],
            reason: table,
          );
          for (final MapEntry(key: column, :value) in rows[i].entries) {
            expect(now[column], value, reason: '$table[$i].$column');
            compared++;
          }
        }
      }
      expect(compared, greaterThan(400));
      expect(
        (after['voucher_codes']!.first['code_cipher']! as Uint8List).toList(),
        [1, 2, 3],
      );

      // EVERY ROW OF EVERY SYNCHRONISABLE TABLE: a valid uuid of its own,
      // this device (number 0), version 1, no author, no shift, no prefix.
      final uuids = <String>{};
      var stamped = 0;
      for (final table in SyncSchema.tables) {
        if (v13NewTables.contains(table) ||
            v14NewTables.contains(table) ||
            v15NewTables.contains(table)) {
          continue;
        }
        expect(before.keys, contains(table));
        for (final row in after[table]!) {
          expectV13Stamp(table, row, deviceId: deviceId);
          expect(uuids.add(SyncSchema.uuidText(row['uuid'])), isTrue,
              reason: 'a uuid twice: $table');
          stamped++;
        }
      }
      // (Each populated table holds at least one row.)
      for (final table in SyncSchema.tables) {
        if (v13NewTables.contains(table) ||
            v14NewTables.contains(table) ||
            v15NewTables.contains(table)) {
          continue;
        }
        expect(after[table], isNotEmpty, reason: table);
      }
      expect(stamped, greaterThan(60));
      // A table that had its own timestamps kept them; the others say when
      // the migration ran.
      expect(after['archive_runs']!.single['created_at'], 1767300000000);
      expect(after['customer_prices']!.first['updated_at'], 1700000000001);
      expect(after['expenses']!.first['updated_at'], 1772323200002);
      expect(after['archived_days']!.first['created_at'],
          state['created_at']);

      // The tables that never travel got no uuid at all.
      for (final table in SyncSchema.localTables) {
        if (v13NewTables.contains(table) ||
            v14NewTables.contains(table) ||
            v15NewTables.contains(table)) {
          continue;
        }
        for (final row in after[table]!) {
          expect(row.containsKey('uuid'), isFalse, reason: table);
        }
      }
      for (final row in [...after['price_changes']!, ...after['cost_changes']!]) {
        expect(row['created_by_user_id'], isNull);
      }

      // NUMBERS: the number a document has IS its number in the series; no
      // prefix. A ledger entry without a receipt has no series number.
      for (final row in after['invoices']!) {
        expect(row['series_no'], row['invoice_no']);
        expect(row['series_prefix'], isNull);
      }
      for (final row in after['invoice_returns']!) {
        expect(row['series_no'], row['return_no']);
      }
      for (final row in after['debt_transactions']!) {
        expect(row['series_no'], row['receipt_no'],
            reason: 'ledger ${row['id']}');
      }
      expect(
        [for (final r in after['debt_transactions']!) r['series_no']],
        [null, 1, 2, null, null, null],
      );

      // THE COUNTERS are where they were, without a block, and no new one.
      expect(after['counters'], [
        for (final row in before['counters']!) {...row, 'block_end': null},
      ]);

      // WHAT IS NEW is empty — but for the three preset roles and the list
      // of the settings that stay on a device. The change log too: the rows
      // that were there before are not "changes made on this device", and
      // the three lines version 13 wrote for the roles went when version 14
      // started the log again in its compact form (nobody had read it).
      for (final table in [
        'users',
        'user_pin_guards',
        'shifts',
        'shift_cash',
        'cash_movements',
        'deleted_rows',
        'change_log',
        'devices',
        'sync_state',
        'sync_peers',
      ]) {
        expect(after[table], isEmpty, reason: table);
      }
      expect(
        [for (final r in after['roles']!) r['preset_key']],
        ['OWNER', 'MANAGER', 'CASHIER'],
      );
      for (final role in after['roles']!) {
        expect(SyncSchema.isUuid(role['uuid']), isTrue);
        expect(uuids.add(SyncSchema.uuidText(role['uuid'])), isTrue);
        expect(role['device_id'], deviceId);
        expect(role['row_version'], 1);
      }
      expect(
        [for (final r in after['local_setting_keys']!) r['key']],
        MigrationV14.localSettingKeys,
      );

      // WHAT THE APP READS from the old rows is what it read.
      final debts = DebtRepository(db);
      expect(await debts.balanceOf(2), balanceSara);
      expect(await debts.balanceOf(1), balanceIbrahim);
      expect(balanceSara, 5000 - 2000 - 1500 + 1500);
      final invoice = (await ArchiveRepository(db).getById(1))!;
      expect(invoice.invoiceNo, 1);
      expect(invoice.items.single.productName, 'Tea');
      // THE SAME PIN KEEPS WORKING, and nobody became a user: no login.
      final pins = PinRepository(SettingsRepository(db));
      expect(await pins.verify('1234'), isA<PinCorrect>());
      expect(await UserRepository(db).hasUsers(), isFalse);

      // THE LEDGER IS STILL NEVER EDITED AND NEVER DELETED — and its new
      // identity is as frozen as the rest of it.
      await expectLater(
        db.update('debt_transactions', {'amount_base_minor': 1},
            where: 'id = 1'),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.delete('debt_transactions', where: 'id = 1'),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('debt_transactions', {'uuid': SyncSchema.newUuid()},
            where: 'id = 1'),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('debt_transactions', {'series_no': 9}, where: 'id = 2'),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        await db.query('debt_transactions', orderBy: 'id'),
        after['debt_transactions'],
      );

      // FROM NOW ON every write is stamped and logged by the database.
      final sync = SyncRepository(db);
      final logged = await sync.changeCount();
      final id = await insertProduct(db, name: 'Coffee');
      final coffee =
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(SyncSchema.isUuid(coffee['uuid']), isTrue);
      expect(uuids.contains(SyncSchema.uuidText(coffee['uuid'])), isFalse);
      expect(coffee['device_id'], deviceId);
      await db.update('products', {'price_minor': 1},
          where: 'name = ?', whereArgs: ['Tea']);
      final tea =
          (await db.query('products', where: 'name = ?', whereArgs: ['Tea']))
              .single;
      expect(tea['row_version'], 2);
      expect(tea['uuid'], after['products']!.first['uuid']);
      expect(await sync.changeCount(), logged + 2);

      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a fresh install and an upgraded one have the same schema — every '
        'table, index and trigger; and of what version 12 had, nothing '
        'changed but the columns appended to its tables', () async {
      final path = await pathOf('souqi_migration_v12_schema_test.db');
      await (await openAtVersion(path, 12)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final fresh = await AppDatabase.open(
          factory: databaseFactoryFfi, path: inMemoryDatabasePath);

      final freshSchema = await schemaOf(fresh.db);
      final migrated = await schemaOf(upgraded.db);
      expect(migrated.keys.toSet(), freshSchema.keys.toSet());
      for (final name in freshSchema.keys) {
        expect(migrated[name], freshSchema[name], reason: name);
      }

      // What version 12 had.
      final v12Path = await pathOf('souqi_migration_v12_was_test.db');
      final v12 = await openAtVersion(v12Path, 12);
      final was = await schemaOf(v12);
      await v12.close();
      await databaseFactoryFfi.deleteDatabase(v12Path);
      for (final MapEntry(key: name, value: sql) in was.entries) {
        if (v16AuditIndexes.contains(name)) continue;
        expect(sqlBefore13(name, freshSchema[name]), sql, reason: name);
      }
      // Every table with a new column is one version 12 had.
      expect(was.keys.toSet().containsAll(v13AddedColumns.keys), isTrue);
      // The ledger's own two triggers above all.
      for (final name in ['trg_debt_no_update', 'trg_debt_no_delete']) {
        expect(freshSchema[name], isNotNull);
        expect(freshSchema[name], was[name]);
      }

      // What is new: the tables, and for every synchronisable table its
      // unique uuid index and its three triggers.
      final added = freshSchema.keys.toSet().difference(was.keys.toSet());
      expect(added.containsAll(v13NewTables), isTrue);
      for (final table in SyncSchema.tables) {
        expect(added, contains('idx_${table}_uuid'));
        expect('${freshSchema['idx_${table}_uuid']}', contains('UNIQUE'));
        for (final event in ['ai', 'au', 'ad']) {
          expect(added, contains(SyncSchema.triggerName(table, event)));
        }
      }
      for (final table in SyncSchema.localTables) {
        expect(added, isNot(contains('idx_${table}_uuid')));
        expect(added, isNot(contains(SyncSchema.triggerName(table, 'ai'))));
      }
      // The same rows either way in the tables both start with (each with a
      // uuid of its own).
      for (final table in [
        'currencies',
        'units',
        'price_levels',
        'expense_categories',
        'roles',
        'settings',
      ]) {
        List<Map<String, Object?>> plain(List<Map<String, Object?>> rows) => [
              for (final row in rows)
                {
                  for (final MapEntry(:key, :value) in row.entries)
                    if (!SyncSchema.columns.containsKey(key) &&
                        // (`settings.updated_at` is the moment of the seed.)
                        key != 'updated_at' &&
                        key != 'rate_updated_at')
                      key: value,
                },
            ];
        expect(
          plain(await upgraded.db.rawQuery('SELECT * FROM $table ORDER BY rowid')),
          plain(await fresh.db.rawQuery('SELECT * FROM $table ORDER BY rowid')),
          reason: table,
        );
      }

      await fresh.close();
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('an empty version-12 database upgrades too, with SQL that sqlite '
        '3.9 knows', () async {
      final path = await pathOf('souqi_migration_v12_empty_test.db');
      await (await openAtVersion(path, 12)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect((await db.rawQuery('PRAGMA user_version')).first.values.first,
          AppDatabase.schemaVersion);
      expect(await db.query('products'), isEmpty);
      expect(await db.query('invoices'), isEmpty);
      expect(await db.query('users'), isEmpty);
      expect(await db.query('roles'), hasLength(3));
      expect(await db.query('local_state'), hasLength(1));
      // The rows a new database starts with have their uuid as well.
      for (final table in SyncSchema.tables) {
        final missing = (await db.rawQuery(
          'SELECT COUNT(*) AS n FROM "$table" WHERE uuid IS NULL',
        ))
            .first['n'];
        expect(missing, 0, reason: table);
      }
      final sql = [
        for (final row in await db
            .rawQuery('SELECT sql FROM sqlite_master WHERE sql IS NOT NULL'))
          '${row['sql']}'.toUpperCase(),
      ].join('\n');
      for (final banned in [
        'ON CONFLICT(',
        'ON CONFLICT (',
        ' OVER (',
        'GENERATED ALWAYS',
        'RETURNING',
        'DO UPDATE',
        'DO NOTHING',
        ' FILTER (',
        // (Not banned: WITHOUT ROWID — sqlite has it since 3.8.2, and
        // version 14 keeps its tombstones in such a table.)
        'IIF(',
        'UNIXEPOCH(',
        ' ->',
      ]) {
        expect(sql, isNot(contains(banned)), reason: banned);
      }
      await upgraded.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });

    test('a database opened again is not migrated again: same device, same '
        'uuids', () async {
      final path = await pathOf('souqi_migration_v13_reopen_test.db');
      var app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final identity = (await SyncRepository(app.db).identity())!;
      final before = await app.db.query('currencies', orderBy: 'code');
      await app.close();
      app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect((await SyncRepository(app.db).identity())!.deviceId,
          identity.deviceId);
      expect(await app.db.query('currencies', orderBy: 'code'), before);
      expect(await app.db.query('roles'), hasLength(3));
      await app.close();
      await databaseFactoryFfi.deleteDatabase(path);
    });
  });
}
