import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v14.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'v13_test_kit.dart';

/// v13 → v14 (app 1.4.0: the shape the multi-device sync reads).
///
/// THE PROMISE OF THIS MIGRATION: nothing a shop sees changes and no row is
/// lost. Every row keeps every value; what changes is HOW A ROW IS NAMED TO
/// ANOTHER DEVICE — its uuid becomes 16 time-ordered bytes, its device the
/// device's NUMBER ('0') — and the change log and the tombstones start
/// again, empty, in their compact form.
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('souqi-v14-test-');
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  });

  String pathOf(String name) => p.join(root.path, name);

  /// The synchronisable tables version 13 had (all of today's but
  /// `devices`).
  final tables13 = [
    for (final table in SyncSchema.tables)
      if (!v14NewTables.contains(table) && !v15NewTables.contains(table))
        table,
  ];

  /// What the migration makes anew on a row; everything else must be what
  /// it was.
  const renewed = {'uuid', 'device_id', 'opened_device_id'};

  Map<String, Object?> without(Map<String, Object?> row, Set<String> columns) =>
      {
        for (final MapEntry(:key, :value) in row.entries)
          if (!columns.contains(key)) key: value,
      };

  Future<int> scalar(Database db, String sql, [List<Object?>? args]) async =>
      ((await db.rawQuery(sql, args)).first.values.first as int?) ?? 0;

  Future<List<String>> columnsOf(Database db, String table) async => [
        for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
          row['name']! as String,
      ];

  /// name → CREATE text of every table, index and trigger, with the white
  /// space evened out.
  Future<Map<String, String?>> normalisedSchema(Database db) async => {
        for (final MapEntry(key: name, value: sql) in (await schemaOf(db)).entries)
          name: sql?.replaceAll(RegExp(r'\s+'), ' ').trim(),
      };

  /// A SHOP OF RELEASE 1.3 with a bit of EVERYTHING it can hold, written
  /// with plain inserts on a version-13 database — its own triggers stamp
  /// every row the way 1.3 did (a 36-character uuid, the install id as the
  /// device) and fill its change log.
  Future<({int closedShift, int openShift, int cashier, int voided})> populate(
    Database old,
  ) async {
    final installId = (await old.query('local_state')).single['device_id']! as String;
    expect(installId, hasLength(36));

    // -- Catalogue: units, products (one changed, one deleted), a level
    // price, a package with its level price.
    final kg = await insertUnit(old);
    final tea = await insertProduct(old, name: 'Tea', unitId: kg, code: '11');
    final sugar = await insertProduct(old, name: 'Sugar', unitId: kg);
    final card = await insertProduct(old,
        name: 'Card 10', kind: 'SERVICE', soldFromCodeStock: 1);
    final gone = await insertProduct(old, name: 'Gone');
    await old.delete('products', where: 'id = ?', whereArgs: [gone]);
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
    await old.update('products', {'price_minor': 8600},
        where: 'id = ?', whereArgs: [tea]);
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

    // -- Settings of every scope: the shop's, this device's, the printer's.
    final settings = SettingsRepository(old);
    await settings.setString(SettingsKeys.shopName, 'Al-Baraka');
    await settings.setString(SettingsKeys.shopName, 'Al-Baraka 2');
    await settings.setString(SettingsKeys.headerText, 'Welcome');
    await settings.setString(SettingsKeys.printerMac, 'AA:BB:CC:DD:EE:FF');
    await settings.setString(SettingsKeys.paperWidthMm, '58');
    await settings.setString(SettingsKeys.outputMode, 'BOTH');
    await settings.setString(SettingsKeys.licenseState, '{"trial":1}');

    // -- An invoice from before anyone signed in, before any prefix.
    final first = await insertInvoice(old,
        invoiceNo: 1,
        subtotalMinor: 21250,
        customerName: 'Ibrahim',
        createdAt: DateTime.utc(2026, 3, 1, 9));
    final teaLine = await insertInvoiceItem(old,
        invoiceId: first,
        productId: tea,
        name: 'Tea',
        qtyThousandths: 2500,
        unitPriceMinor: 8500);

    // -- Users: a role of the shop's own, the owner, a cashier — who signs
    // in on a device that has a name and a prefix.
    await old.insert('roles', {
      'name': 'Night shift',
      'permissions': '["sell","returns"]',
      'discount_max_bp': 500,
      'sort_order': 3,
    });
    final owner = await old.insert('users', {
      'name': 'Tarek',
      'role_id': 1,
      'is_primary': 1,
    });
    final cashier = await old.insert('users', {
      'name': 'Sami',
      'role_id': 3,
      'pin_hash': 'pbkdf2-sha256\$1000\$aGFzaA==',
      'pin_salt': 'c2FsdA==',
      'color': 0xFF336699,
      'initials': 'SA',
    });
    await old.insert('user_pin_guards',
        {'user_id': cashier, 'failed_attempts': 2, 'locked_until': 5});
    await old.update('local_state', {
      'user_id': cashier,
      'device_name': 'Counter 1',
      'number_prefix': 'K',
    });

    // -- A shift that was opened, sold in, counted and CLOSED.
    const t0 = 1772600000000;
    final closedShift = await old.insert('shifts', {
      'shift_no': 1,
      'series_prefix': 'K',
      'user_id': cashier,
      'owner_key': cashier,
      'user_name': 'Sami',
      'opened_device_id': installId,
      'opened_at': t0,
      'base_currency_code': 'SYP',
    });
    await old.insert('shift_cash', {
      'shift_id': closedShift,
      'currency_code': 'SYP',
      'opening_minor': 5000,
    });
    final second = await insertInvoice(old,
        invoiceNo: 2, createdAt: DateTime.utc(2026, 3, 4, 9));
    await insertInvoiceItem(old,
        invoiceId: second, productId: sugar, name: 'Sugar');
    final cardLine = await insertInvoiceItem(old,
        invoiceId: second, productId: card, name: 'Card 10', sortOrder: 1);
    await old.insert('cash_movements', {
      'shift_id': closedShift,
      'kind': 'IN',
      'amount_minor': 300,
      'currency_code': 'SYP',
      'reason': 'change',
      'created_at': t0 + 1000,
    });
    await old.update(
      'shift_cash',
      {
        'sales_minor': 1000,
        'refunds_minor': 0,
        'payments_minor': 0,
        'expenses_minor': 0,
        'cash_in_minor': 300,
        'cash_out_minor': 0,
        'expected_minor': 6300,
        'counted_minor': 6200,
        'difference_minor': -100,
        'denominations': '{"5000":1,"1000":1,"200":1}',
        'rate_num': 1,
        'rate_den': 1,
        'difference_base_minor': -100,
      },
      where: 'shift_id = ?',
      whereArgs: [closedShift],
    );
    await old.update(
      'shifts',
      {
        'closed_at': t0 + 3600000,
        'closed_by_user_id': cashier,
        'closed_by_name': 'Sami',
        'blind_close': 1,
        'note': 'ok',
        'summary': '{"invoices":1}',
        'difference_base_minor': -100,
      },
      where: 'id = ?',
      whereArgs: [closedShift],
    );
    await old.insert('cash_movements', {
      'shift_id': closedShift,
      'kind': 'ADJUSTMENT',
      'amount_minor': 100,
      'currency_code': 'SYP',
      'reason': 'found under the tray',
      'approved_by_user_id': owner,
      'created_at': t0 + 4000000,
    });

    // -- The shift that is OPEN when the update arrives.
    final openShift = await old.insert('shifts', {
      'shift_no': 2,
      'series_prefix': 'K',
      'user_id': cashier,
      'owner_key': cashier,
      'user_name': 'Sami',
      'opened_device_id': installId,
      'opened_at': t0 + 5000000,
      'base_currency_code': 'SYP',
    });
    for (final (currency, opening) in [('SYP', 1000), ('USD', 0)]) {
      await old.insert('shift_cash', {
        'shift_id': openShift,
        'currency_code': currency,
        'opening_minor': opening,
      });
    }
    await old.insert('cash_movements', {
      'shift_id': openShift,
      'kind': 'OUT',
      'amount_minor': 250,
      'currency_code': 'SYP',
      'reason': 'tea',
      'created_at': t0 + 5001000,
    });

    // -- Sales in the open shift: one voided, one on credit.
    final voided = await insertInvoice(old,
        invoiceNo: 3, createdAt: DateTime.utc(2026, 3, 5, 9));
    await insertInvoiceItem(old,
        invoiceId: voided, productId: sugar, name: 'Sugar');
    await old.update(
      'invoices',
      {'voided_at': 1772700000000, 'void_reason': 'wrong customer'},
      where: 'id = ?',
      whereArgs: [voided],
    );
    final credit = await insertInvoice(old,
        invoiceNo: 4,
        subtotalMinor: 5000,
        customerName: 'Sara',
        createdAt: DateTime.utc(2026, 3, 6, 9));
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

    // -- The ledger: a debt from a sale (linked to its invoice), a payment
    // with a receipt, a second payment and its reversal, a manual debt, a
    // return entry.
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

    // -- Expenses: a category of the shop's own, a recurring one and its
    // entry of the month, one from the drawer.
    final category = await old.insert('expense_categories', {
      'name': 'Generator',
      'sort_order': 9,
      'created_at': 1767225600000,
    });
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
      'category_id': category,
      'amount_minor': 3000,
      'currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'amount_base_minor': 3000,
      'spent_at': 1772400000000,
      'note': 'diesel',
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

    // -- The audit log and the counters — among them the two that speak of
    // the old change log's sequence.
    await old.insert('audit_log', {
      'created_at': 1772600000001,
      'action': 'INVOICE_VOID',
      'entity_type': 'invoice',
      'entity_id': voided,
      'details': '{"no":3}',
    });
    await old.insert('audit_log', {'created_at': 1772600000002, 'action': 'ZZ'});
    await old.update('counters', {'value': 4},
        where: 'name = ?', whereArgs: ['invoice_no']);
    for (final MapEntry(key: name, :value) in {
      'receipt_no': 2,
      'return_no': 1,
      'shift_no': 2,
      'change_log_floor': 17,
      'change_log_compacted': 40,
    }.entries) {
      await old.insert('counters', {'name': name, 'value': value});
    }
    return (
      closedShift: closedShift,
      openShift: openShift,
      cashier: cashier,
      voided: voided,
    );
  }

  group('v13 → v14 (the shape the multi-device sync reads)', () {
    test('a populated version-13 database: no row is lost and no value '
        'changes; every row gets a 16-byte time-ordered uuid and the device '
        'number 0; the change log and the tombstones start again, empty',
        () async {
      final path = pathOf('shop13.db');
      final old = await openAtVersion(path, 13);
      expect(await scalar(old, 'PRAGMA user_version'), 13);
      final shop = await populate(old);
      final before = await dumpDatabase(old);
      final schema13 = await schemaOf(old);

      // WHAT 1.3 LEFT: a row in every synchronisable table, each with a
      // 36-character uuid and the install id as its device; a change log,
      // a tombstone.
      final state13 = before['local_state']!.single;
      final installId = state13['device_id']! as String;
      for (final table in tables13) {
        expect(before[table], isNotEmpty, reason: table);
        for (final row in before[table]!) {
          expect(row['uuid'], isA<String>(), reason: table);
          expect(row['uuid'], hasLength(36), reason: table);
          expect(row['device_id'], installId, reason: table);
          expect(row['created_at'], isNotNull, reason: table);
        }
      }
      expect(before['change_log']!.length, greaterThan(50));
      expect(before['deleted_rows'], hasLength(1));
      expect(before['shifts']!.map((s) => s['opened_device_id']).toSet(),
          {installId});
      // Rows with a history: versions above 1, authors, a shift.
      expect(
        before['products']!.firstWhere((r) => r['name'] == 'Tea')['row_version'],
        3,
      );
      expect(
        before['invoices']!.map((r) => r['shift_id']),
        [null, shop.closedShift, shop.openShift, shop.openShift],
      );
      expect(
        before['invoices']!.map((r) => r['series_prefix']),
        [null, 'K', 'K', 'K'],
      );
      expect(before['invoices']![2]['voided_by_user_id'], shop.cashier);
      expect(before['invoices']![2]['void_shift_id'], shop.openShift);
      await old.close();

      // ---- THE UPDATE TO 1.4 ARRIVES.
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect(await scalar(db, 'PRAGMA user_version'), AppDatabase.schemaVersion);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(await db.rawQuery('PRAGMA integrity_check'), [
        {'integrity_check': 'ok'},
      ]);

      final after = await dumpDatabase(db);
      dropSchema15(after);
      expect(after.keys.toSet(), {...before.keys, ...v14NewTables});

      // ---- NO ROW LOST, NO VALUE CHANGED: every table has every row it
      // had, in the same order, and every column that is not the row's id
      // for other devices holds what it held — its version, its times, its
      // author, its shift, its prefix, the card code's cipher.
      var compared = 0;
      for (final MapEntry(key: table, value: rows) in before.entries) {
        switch (table) {
          case 'change_log' || 'deleted_rows':
            // Made again, empty (below).
            continue;
          case 'local_state':
            // (Below: every old column as it was, and the new ones.)
            continue;
          case 'counters':
            // The two counters that spoke of the old log's sequence went
            // with it; every other one is where it was — and one is new
            // (app 1.4.1): the note that this file, which holds a shop, is
            // worth a VACUUM once it is open (schema14_vacuum_test.dart).
            expect(
              after[table],
              [
                for (final row in rows)
                  if (!const {'change_log_floor', 'change_log_compacted'}
                      .contains(row['name']))
                    row,
                {
                  'name': MigrationV14.vacuumCounter,
                  'value': MigrationV14.vacuumDue,
                  'block_end': null,
                },
              ],
            );
            expect(after[table]!.map((r) => r['name']), [
              'invoice_no',
              'receipt_no',
              'return_no',
              'shift_no',
              'schema14_vacuum',
            ]);
          default:
            expect(after[table], hasLength(rows.length), reason: table);
            for (var i = 0; i < rows.length; i++) {
              final now = after[table]![i];
              expect(now.keys.toList(), rows[i].keys.toList(), reason: table);
              expect(
                without(now, renewed),
                without(rows[i], renewed),
                reason: '$table[$i]',
              );
              compared += rows[i].length;
            }
        }
      }
      expect(compared, greaterThan(1500));
      expect(
        (after['voucher_codes']!.first['code_cipher']! as Uint8List).toList(),
        [1, 2, 3],
      );
      for (final table in tables13) {
        expect(
          [for (final row in after[table]!) row['row_version']],
          [for (final row in before[table]!) row['row_version']],
          reason: '$table: versions',
        );
      }

      // ---- EVERY UUID: 16 bytes, stored as a blob, unique in its table,
      // and it starts with the moment the row was made.
      for (final table in tables13) {
        expect(
          await scalar(
            db,
            'SELECT COUNT(*) FROM "$table" '
            "WHERE typeof(uuid) != 'blob' OR length(uuid) != 16 "
            'OR uuid IS NULL',
          ),
          0,
          reason: '$table: 16 bytes, stored as a blob',
        );
        final uuids = <String>{};
        for (final row in after[table]!) {
          final uuid = row['uuid'];
          expect(SyncSchema.isUuid(uuid), isTrue, reason: table);
          expect(uuids.add(SyncSchema.uuidText(uuid)), isTrue,
              reason: 'a uuid twice: $table');
          expect(
            SyncSchema.uuidTime(uuid! as Uint8List).millisecondsSinceEpoch,
            row['created_at'],
            reason: '$table: the time in the uuid is the row\'s created_at',
          );
        }
        expect(
          await scalar(db, 'SELECT COUNT(DISTINCT uuid) FROM "$table"'),
          after[table]!.length,
          reason: table,
        );
        // No version-13 id survives in any form.
        expect(
          await scalar(
            db,
            'SELECT COUNT(*) FROM "$table" WHERE device_id IS NOT ? '
            "OR typeof(device_id) != 'text'",
            ['0'],
          ),
          0,
          reason: '$table: device 0, as text',
        );
      }
      expect(after['shifts']!.map((s) => s['opened_device_id']).toSet(), {'0'});
      // A code nobody reserved stays nobody's (a shop of one device).
      expect(
        after['voucher_codes']!.map((c) => c['reserved_device_id']).toSet(),
        {null},
      );

      // ---- THE CHANGE LOG AND THE TOMBSTONES: empty, in the new shape —
      // and the sequence starts again.
      expect(after['change_log'], isEmpty);
      expect(after['deleted_rows'], isEmpty);
      expect(await columnsOf(db, 'change_log'),
          ['seq', 'tbl', 'row_uuid', 'op', 'at', 'device_no', 'cols']);
      expect(await columnsOf(db, 'deleted_rows'), [
        'tbl',
        'row_uuid',
        'row_version',
        'deleted_at',
        'device_no',
        'deleted_by_user_id',
        'natural_key',
      ]);
      final sync = SyncRepository(db);
      expect(await sync.head(), 0);
      expect(await sync.floor(), 0);
      expect(await sync.changeCount(), 0);

      // ---- THIS DEVICE: the SAME install id, name, prefix and user; in
      // its shop of one it is device 0, standalone, nothing refused, its
      // own clock.
      final state = after['local_state']!.single;
      for (final MapEntry(key: column, :value) in state13.entries) {
        expect(state[column], value, reason: 'local_state.$column');
      }
      expect(state['device_id'], installId);
      expect(without(state, state13.keys.toSet()), {
        'device_no': 0,
        'role': 'S',
        'shop_id': null,
        'epoch': 0,
        'clock_offset_ms': 0,
        'ro_mask': 0,
      });
      final identity = (await sync.identity())!;
      expect(identity.deviceId, installId);
      expect(SyncRepository.isInstallId(identity.deviceId), isTrue);
      expect(identity.deviceName, 'Counter 1');
      expect(identity.numberPrefix, 'K');
      expect(identity.deviceNo, 0);
      expect(identity.role, DeviceRole.standalone);
      expect(identity.shopId, isNull);
      expect(await sync.currentUserId(), shop.cashier);

      // ---- WHAT IS NEW: no device, no peer, nothing known about a sync —
      // and the list of the settings that stay on a device.
      expect(after['devices'], isEmpty);
      expect(after['sync_state'], isEmpty);
      expect(after['sync_peers'], isEmpty);
      expect(
        [for (final row in after['local_setting_keys']!) row['key']],
        MigrationV14.localSettingKeys,
      );

      // ---- WHAT MUST NEVER BE EDITED STILL IS NOT: the closed shift (the
      // guard stood aside for the migration's one statement and is back,
      // word for word), the ledger, a ledger entry's identity.
      for (final name in [
        'trg_shift_closed_frozen',
        'trg_debt_identity_frozen',
        'trg_debt_no_update',
        'trg_debt_no_delete',
        'trg_shift_cash_frozen',
        'trg_cash_movement_frozen',
      ]) {
        expect(
          (await schemaOf(db))[name],
          schema13[name],
          reason: '$name is what version 13 made it',
        );
        expect(schema13[name], isNotNull, reason: name);
      }
      await expectLater(
        db.update('shifts', {'note': 'changed'},
            where: 'id = ?', whereArgs: [shop.closedShift]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('shifts', {'opened_device_id': '1'},
            where: 'id = ?', whereArgs: [shop.closedShift]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('shift_cash', {'counted_minor': 1},
            where: 'shift_id = ?', whereArgs: [shop.closedShift]),
        throwsA(isA<DatabaseException>()),
      );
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
      final again = await dumpDatabase(db);
      dropSchema15(again);
      expect(again, after, reason: 'nothing of that was written');

      // ---- FROM NOW ON every write is stamped and logged in the new
      // shape.
      final started = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = await insertProduct(db, name: 'Coffee');
      var coffee =
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(SyncSchema.isUuid(coffee['uuid']), isTrue);
      expect(coffee['device_id'], '0');
      expect(coffee['row_version'], 1);
      expect(coffee['created_by_user_id'], shop.cashier);
      final uuid = SyncSchema.uuidText(coffee['uuid']);
      var lines = await sync.changes();
      expect(lines, hasLength(1));
      expect(lines.single.seq, 1);
      expect(lines.single.table, 'products');
      expect(lines.single.rowUuid, uuid);
      expect(lines.single.op, 'I');
      expect(lines.single.deviceNo, 0);
      expect(lines.single.cols, isNull);
      expect(lines.single.at.millisecondsSinceEpoch,
          inInclusiveRange(started - 2000, started + 60000));

      await db.update('products', {'price_minor': 4242},
          where: 'id = ?', whereArgs: [id]);
      coffee =
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(coffee['row_version'], 2);
      expect(coffee['updated_by_user_id'], shop.cashier);
      expect(SyncSchema.uuidText(coffee['uuid']), uuid);
      lines = await sync.changes();
      expect(lines.map((e) => e.op), ['I', 'U']);
      expect(
        lines.last.cols,
        1 <<
            SyncSchema.columnBit(
              (await SyncSchema.mergeColumns(db, 'products'))
                  .indexOf('price_minor'),
            ),
      );
      // The same value again is no change.
      await db.update('products', {'price_minor': 4242},
          where: 'id = ?', whereArgs: [id]);
      expect(await sync.changeCount(), 2);

      // A row from before the update: its version goes on from where it
      // was, under the uuid the migration gave it.
      final teaBefore = after['products']!.firstWhere((r) => r['name'] == 'Tea');
      await db.update('products', {'price_minor': 1},
          where: 'name = ?', whereArgs: ['Tea']);
      final tea = (await db.query('products', where: "name = 'Tea'")).single;
      expect(tea['row_version'], 4);
      expect(tea['uuid'], teaBefore['uuid']);
      expect((await sync.changes()).last.rowUuid,
          SyncSchema.uuidText(teaBefore['uuid']));

      await db.delete('products', where: 'id = ?', whereArgs: [id]);
      final tombstone = (await db.query('deleted_rows')).single;
      expect(SyncSchema.tableOf(tombstone['tbl']! as int), 'products');
      expect(SyncSchema.uuidText(tombstone['row_uuid']), uuid);
      expect(tombstone['row_version'], 3);
      expect(tombstone['device_no'], 0);
      expect(tombstone['deleted_by_user_id'], shop.cashier);
      expect((await sync.changes()).map((e) => e.op), ['I', 'U', 'U', 'D']);

      // THE SHIFT THAT WAS OPEN IS STILL THE CASHIER'S OPEN SHIFT: the next
      // sale is attached to it, under the device's prefix, and a void is
      // stamped with it.
      final sale = await insertInvoice(db, invoiceNo: 5);
      final saleRow =
          (await db.query('invoices', where: 'id = ?', whereArgs: [sale])).single;
      expect(saleRow['shift_id'], shop.openShift);
      expect(saleRow['series_prefix'], 'K');
      expect(saleRow['series_no'], 5);
      expect(saleRow['cashier_name'], 'Sami');
      expect(saleRow['device_id'], '0');
      await db.update('invoices', {'voided_at': started},
          where: 'id = ?', whereArgs: [sale]);
      final voidedRow =
          (await db.query('invoices', where: 'id = ?', whereArgs: [sale])).single;
      expect(voidedRow['voided_by_user_id'], shop.cashier);
      expect(voidedRow['void_shift_id'], shop.openShift);
      // …and the closed one takes nothing but an adjustment.
      await expectLater(
        db.insert('cash_movements', {
          'shift_id': shop.closedShift,
          'kind': 'IN',
          'amount_minor': 1,
          'currency_code': 'SYP',
          'reason': 'late',
          'created_at': started,
        }),
        throwsA(isA<DatabaseException>()),
      );

      await upgraded.close();
    });

    test('the settings that stay on a device: the list the migration wrote '
        'is the app\'s own, every key of it is a device or a printer '
        'setting, and a start of the app makes the table say what the app '
        'says today', () async {
      // The frozen list is what `SettingsKeys.localKeys` was in 1.4.0.
      expect(MigrationV14.localSettingKeys.toSet(),
          hasLength(MigrationV14.localSettingKeys.length));
      for (final key in MigrationV14.localSettingKeys) {
        expect(
          SettingsKeys.scopeOf(key),
          anyOf(SettingScope.device, SettingScope.printer),
          reason: '$key is frozen as a setting that never leaves a device',
        );
        expect(SettingsKeys.localKeys, contains(key));
      }

      final path = pathOf('keys13.db');
      await (await openAtVersion(path, 13)).close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      Future<List<Object?>> stored() async => [
            for (final row in await db.query('local_setting_keys', orderBy: 'key'))
              row['key'],
          ];
      expect(await stored(), [...MigrationV14.localSettingKeys]..sort());

      // A key a later version keeps on the device, and one it no longer
      // does: the table follows the app, without a schema step.
      await db.delete('local_setting_keys',
          where: 'key = ?', whereArgs: [SettingsKeys.printerMac]);
      await db.insert('local_setting_keys', {'key': 'zz_no_longer_local'});
      final sync = SyncRepository(db);
      await sync.refreshLocalSettingKeys();
      expect(await stored(), SettingsKeys.localKeys);
      expect(SettingsKeys.localKeys, contains(SettingsKeys.printerMac));
      // Nothing of that is a change of the shop's data.
      expect(await sync.changeCount(), 0);
      // Again: nothing to do.
      await sync.refreshLocalSettingKeys();
      expect(await stored(), SettingsKeys.localKeys);
      await upgraded.close();
    });

    test('a migrated database and a freshly created one have the same '
        'schema — every table, column, index and trigger', () async {
      final path = pathOf('schema13.db');
      final old = await openAtVersion(path, 13);
      await populate(old);
      final schema13 = await schemaOf(old);
      await old.close();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final fresh = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: pathOf('fresh14.db'),
      );

      final migrated = await normalisedSchema(upgraded.db);
      final created = await normalisedSchema(fresh.db);
      expect(migrated.keys.toSet(), created.keys.toSet());
      for (final name in created.keys) {
        expect(migrated[name], created[name], reason: name);
      }
      // The columns, in their order, with their types and defaults.
      final tables = await fresh.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
      );
      expect(tables.length, greaterThan(40));
      for (final row in tables) {
        final table = row['name']! as String;
        expect(
          await upgraded.db.rawQuery('PRAGMA table_info("$table")'),
          await fresh.db.rawQuery('PRAGMA table_info("$table")'),
          reason: table,
        );
        expect(
          {
            for (final index
                in await upgraded.db.rawQuery('PRAGMA index_list("$table")'))
              (index['name'], index['unique'], index['partial']),
          },
          {
            for (final index
                in await fresh.db.rawQuery('PRAGMA index_list("$table")'))
              (index['name'], index['unique'], index['partial']),
          },
          reason: '$table: indices',
        );
      }

      // WHAT VERSION 14 MADE: the four tables, the uuid index and the
      // three triggers of `devices`, the owner of a card code, the series
      // index.
      final v14 = await openAtVersion(pathOf('schema14.db'), 14);
      final schema14 = (await schemaOf(v14)).keys.toSet();
      await v14.close();
      final added = schema14.difference(schema13.keys.toSet());
      final expected = {
        ...v14NewTables,
        'idx_devices_uuid',
        for (final event in ['ai', 'au', 'ad'])
          SyncSchema.triggerName('devices', event),
        'trg_voucher_sold_owner',
        'idx_invoices_series',
        // The links without REFERENCES into tables whose ids come back
        // (SyncSchema.softLinks): what clears them, and what finds them.
        for (final link in SyncSchema.softLinks)
          SyncSchema.softLinkTriggerName(link.parent, 'ad'),
        for (final table in SyncSchema.softLinkWrittenLate)
          SyncSchema.softLinkTriggerName(table, 'ai'),
        'idx_audit_product',
        'idx_audit_entity',
        'idx_codes_sold_customer',
      };
      expect(added, containsAll(expected));
      expect(SyncSchema.softLinkIndexes, hasLength(3));
      // Anything else that is new is an index of the tables this version
      // made (again) — nothing else was added to a table of the shop's data.
      for (final name in added.difference(expected)) {
        final object = (await fresh.db.rawQuery(
          'SELECT type, tbl_name FROM sqlite_master WHERE name = ?',
          [name],
        ))
            .single;
        expect(object['type'], 'index', reason: name);
        expect(
          {'change_log', 'deleted_rows', ...v14NewTables},
          contains(object['tbl_name']),
          reason: name,
        );
      }
      expect(
        schema13.keys.toSet().difference(created.keys.toSet()),
        {'idx_audit_created'},
        reason: 'version 16 reads the activity log by another index',
      );
      // What it made AGAIN: the change log, the tombstones, and every
      // trigger that reads the device. Everything else is word for word
      // what version 13 left — every table of the shop's data above all.
      final unnormalised = await schemaOf(upgraded.db);
      final remade = {
        'change_log',
        'deleted_rows',
        'local_state',
        'trg_invoice_void_stamp',
        for (final table in tables13)
          for (final event in ['ai', 'au', 'ad'])
            SyncSchema.triggerName(table, event),
      };
      for (final MapEntry(key: name, value: sql) in schema13.entries) {
        if (remade.contains(name)) continue;
        if (v16AuditIndexes.contains(name)) continue;
        if (v18CashTriggers.contains(name)) {
          // The same rule, but for the sync's own transactions.
          expect(
            unnormalised[name]?.replaceFirst(
              RegExp(r'\s+WHEN \(SELECT paused FROM local_state WHERE id = 1\)'
                  ' = 0'),
              '',
            ),
            sql,
            reason: name,
          );
          continue;
        }
        expect(sqlBefore15(name, unnormalised[name]), sql, reason: name);
      }
      for (final name in remade) {
        expect(unnormalised[name], isNot(schema13[name]), reason: name);
      }
      // Every synchronisable table: the unique uuid index and the three
      // triggers; no local table has either.
      for (final table in SyncSchema.tables) {
        expect('${created['idx_${table}_uuid']}', contains('UNIQUE'),
            reason: table);
        for (final event in ['ai', 'au', 'ad']) {
          expect(created.keys, contains(SyncSchema.triggerName(table, event)));
        }
      }
      for (final table in SyncSchema.localTables) {
        expect(created.keys, contains(table));
        expect(created.keys, isNot(contains('idx_${table}_uuid')));
        expect(created.keys,
            isNot(contains(SyncSchema.triggerName(table, 'ai'))));
      }
      // SQL that sqlite 3.9 (Android 7) knows.
      final sql = [
        for (final text in unnormalised.values)
          if (text != null) text.toUpperCase(),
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
        'IIF(',
        'UNIXEPOCH(',
        ' ->',
        'JSON_',
        'UNHEX(',
        ' STRICT',
      ]) {
        expect(sql, isNot(contains(banned)), reason: banned);
      }

      await fresh.close();
      await upgraded.close();
    });

    test('an empty version-13 database (a new install of 1.3) upgrades too: '
        'the rows it started with are device 0\'s, with new ids, and the '
        'three lines version 13 logged for the preset roles are gone',
        () async {
      final path = pathOf('empty13.db');
      final old = await openAtVersion(path, 13);
      final before = await dumpDatabase(old);
      expect(before['change_log'], hasLength(3));
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect(await scalar(db, 'PRAGMA user_version'), AppDatabase.schemaVersion);
      final after = await dumpDatabase(db);
      dropSchema15(after);
      var rows = 0;
      for (final table in tables13) {
        expect(after[table], hasLength(before[table]!.length), reason: table);
        for (var i = 0; i < after[table]!.length; i++) {
          final row = after[table]![i];
          expect(without(row, renewed), without(before[table]![i], renewed),
              reason: table);
          expect(SyncSchema.isUuid(row['uuid']), isTrue, reason: table);
          expect(row['device_id'], '0', reason: table);
          expect(
            SyncSchema.uuidTime(row['uuid']! as Uint8List)
                .millisecondsSinceEpoch,
            row['created_at'],
            reason: table,
          );
          rows++;
        }
      }
      expect(rows, greaterThan(15));
      expect(after['roles']!.map((r) => r['preset_key']),
          ['OWNER', 'MANAGER', 'CASHIER']);
      expect(after['change_log'], isEmpty);
      expect(after['products'], isEmpty);
      expect(await SyncRepository(db).head(), 0);
      await upgraded.close();
    });

    test('links the schema never declared, into tables whose ids come back '
        '(SyncSchema.softLinks): those that point at no row are cleared, '
        'the others stay — and from now on a link goes with its row',
        () async {
      final path = pathOf('soft13.db');
      final old = await openAtVersion(path, 13);
      final tea = await insertProduct(old, name: 'Tea');
      final ahmad = await insertCustomer(old);
      final batch = await insertVoucherBatch(old, productId: tea);
      final sold = await insertVoucherCode(old,
          productId: tea, batchId: batch, codeHash: 'h1');
      final lostCode = await insertVoucherCode(old,
          productId: tea, batchId: batch, codeHash: 'h2');
      await old.update('voucher_codes', {'sold_customer_id': ahmad},
          where: 'id = ?', whereArgs: [sold]);
      await old.update('voucher_codes', {'sold_customer_id': ahmad + 70},
          where: 'id = ?', whereArgs: [lostCode]);
      // Written AFTER the rows they are about, as a real line is: since app
      // 1.4.1 a link to a row that was made after the line was written is
      // not believed either (test/data/soft_link_repair_test.dart).
      final written = DateTime.now().millisecondsSinceEpoch + 60000;
      Future<int> line(Map<String, Object?> values) => old.insert(
          'audit_log', {'created_at': written, 'action': 'X', ...values});
      final kept = await line(
          {'product_id': tea, 'entity_type': 'customer', 'entity_id': ahmad});
      final lost = await line({
        'product_id': tea + 50,
        'entity_type': 'product',
        'entity_id': tea + 50,
      });
      final gone = await line({'entity_type': 'batch', 'entity_id': batch + 9});
      // A subject that is no row of the shop: its number is not a link.
      final other =
          await line({'entity_type': 'price_change', 'entity_id': 999});
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      Future<Map<String, Object?>> auditLine(int id) async =>
          (await db.query('audit_log', where: 'id = ?', whereArgs: [id]))
              .single;
      Future<Object?> buyerOf(int id) async => (await db.query('voucher_codes',
              where: 'id = ?', whereArgs: [id]))
          .single['sold_customer_id'];

      expect((await auditLine(kept))['product_id'], tea);
      expect((await auditLine(kept))['entity_id'], ahmad);
      expect((await auditLine(lost))['product_id'], isNull);
      expect((await auditLine(lost))['entity_id'], isNull);
      expect((await auditLine(gone))['entity_id'], isNull);
      expect((await auditLine(other))['entity_id'], 999);
      expect(await buyerOf(sold), ahmad);
      expect(await buyerOf(lostCode), isNull);

      // From now on: the customer goes, and what pointed at them points at
      // nothing — one tombstone, no line for the rows that let go.
      final head = await SyncRepository(db).head();
      await db.delete('customers', where: 'id = ?', whereArgs: [ahmad]);
      expect(await SyncRepository(db).head(), head + 1);
      expect((await auditLine(kept))['entity_id'], isNull);
      expect((await auditLine(kept))['product_id'], tea);
      expect((await auditLine(kept))['row_version'], 1);
      expect(await buyerOf(sold), isNull);
      // …and a line written about a row that is already gone.
      final late = await db.insert('audit_log', {
        'created_at': 1772600000001,
        'action': 'X',
        'entity_type': 'customer',
        'entity_id': ahmad,
        'product_id': tea,
      });
      expect((await auditLine(late))['entity_id'], isNull);
      expect((await auditLine(late))['product_id'], tea);
      expect((await auditLine(late))['row_version'], 1);
      await upgraded.close();
    });

    test('a version-13 file that is nobody\'s device (the database inside a '
        'backup made by 1.3): migrated the same way, its triggers stay '
        'silent, and it becomes a device when it is given an identity',
        () async {
      final path = pathOf('snapshot13.db');
      final old = await openAtVersion(path, 13);
      await populate(old);
      // What a snapshot leaves out.
      await old.delete('local_state');
      await old.delete('change_log');
      final before = await dumpDatabase(old);
      await old.close();

      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final db = upgraded.db;
      expect(await scalar(db, 'PRAGMA user_version'), AppDatabase.schemaVersion);
      expect(await db.query('local_state'), isEmpty);
      final after = await dumpDatabase(db);
      dropSchema15(after);
      for (final table in tables13) {
        expect(after[table], hasLength(before[table]!.length), reason: table);
        for (var i = 0; i < after[table]!.length; i++) {
          final row = after[table]![i];
          expect(without(row, renewed), without(before[table]![i], renewed),
              reason: table);
          expect(SyncSchema.isUuid(row['uuid']), isTrue, reason: table);
          expect(row['device_id'], '0', reason: table);
        }
      }
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      // Nobody's device: a write is not stamped and not logged.
      final sync = SyncRepository(db);
      expect(await sync.identity(), isNull);
      final id = await insertProduct(db, name: 'Written by a restore');
      var row =
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(row['uuid'], isNull);
      expect(await sync.changeCount(), 0);

      // Given an identity, it is a device like any other — number 0.
      final identity = await sync.ensureIdentity();
      expect(SyncRepository.isInstallId(identity.deviceId), isTrue);
      expect(identity.deviceNo, 0);
      expect(identity.role, DeviceRole.standalone);
      row =
          (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(SyncSchema.isUuid(row['uuid']), isTrue);
      expect(row['device_id'], '0');
      expect(row['row_version'], 1);
      await db.update('products', {'price_minor': 7},
          where: 'id = ?', whereArgs: [id]);
      expect((await sync.changes()).map((e) => '${e.table}:${e.op}'),
          ['products:U']);
      await upgraded.close();
    });

    test('a database opened again is not migrated again: the same device, '
        'the same uuids', () async {
      final path = pathOf('reopen13.db');
      final old = await openAtVersion(path, 13);
      await populate(old);
      await old.close();
      var app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      final first = await dumpDatabase(app.db);
      await app.close();
      app = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await dumpDatabase(app.db), first);
      await app.close();
    });
  });

  /// HOW LONG A REAL SHOP WAITS: 50,000 invoices and 150,000 lines, written
  /// the way 1.3 left them, on a file.
  ///
  ///     SOUQI_PERF=1 flutter test test/data/migration_v14_test.dart
  test(
    'timing: the migration of 50,000 invoices and 150,000 lines',
    () async {
      const invoices = 50000;
      const linesEach = 3;
      final path = pathOf('big13.db');
      final old = await openAtVersion(path, 13);
      final installId =
          (await old.query('local_state')).single['device_id']! as String;
      final product = await insertProduct(old, name: 'Sugar');
      final customer = await insertCustomer(old);

      // Written with the triggers standing still (compiling them into
      // 200,000 inserts is not what is measured here), then stamped the way
      // version 13 stamped a row: a 36-character uuid, the install id.
      await old.update('local_state', {'paused': 1});
      const day = Duration.millisecondsPerDay;
      final start = DateTime.utc(2025).millisecondsSinceEpoch;
      for (var from = 0; from < invoices; from += 5000) {
        await old.transaction((txn) async {
          final batch = txn.batch();
          for (var i = from; i < from + 5000; i++) {
            final at = start + (i * (365 * day ~/ invoices));
            batch.insert('invoices', {
              'id': i + 1,
              'invoice_no': i + 1,
              'series_no': i + 1,
              'created_at': at,
              'currency_code': 'SYP',
              'base_currency_code': 'SYP',
              'rate_num': 1,
              'rate_den': 1,
              'subtotal_minor': 3000,
              'discount_minor': 0,
              'total_minor': 3000,
              'total_base_minor': 3000,
            });
            for (var line = 0; line < linesEach; line++) {
              batch.insert('invoice_items', {
                'invoice_id': i + 1,
                'product_id': product,
                'sort_order': line,
                'product_name': 'Sugar',
                'product_name_norm': 'sugar',
                'kind': 'GOODS',
                'qty_thousandths': 1000,
                'orig_unit_price_minor': 1000,
                'orig_currency_code': 'SYP',
                'orig_rate_num': 1,
                'orig_rate_den': 1,
                'unit_price_minor': 1000,
                'line_total_minor': 1000,
              });
            }
            // Every tenth sale on credit: a ledger entry that points at it.
            if (i % 10 == 0) {
              batch.insert('debt_transactions', {
                'customer_id': customer,
                'type': 'DEBT',
                'direction': 1,
                'amount_base_minor': 3000,
                'invoice_id': i + 1,
                'invoice_no': i + 1,
                'created_at': at,
                'recorded_at': at,
              });
            }
          }
          await batch.commit(noResult: true);
        });
      }
      const uuid13 = "(lower(hex(randomblob(4))) || '-' || "
          "lower(hex(randomblob(2))) || '-4' || "
          "substr(lower(hex(randomblob(2))), 2) || '-' || "
          "substr('89ab', 1 + (random() & 3), 1) || "
          "substr(lower(hex(randomblob(2))), 2) || '-' || "
          'lower(hex(randomblob(6))))';
      for (final table in ['invoices', 'invoice_items', 'debt_transactions']) {
        await old.rawUpdate(
          'UPDATE "$table" SET uuid = $uuid13, device_id = ?, '
          'row_version = 1, created_at = COALESCE(created_at, ?), '
          'updated_at = COALESCE(updated_at, created_at, ?) '
          'WHERE uuid IS NULL',
          [installId, start, start],
        );
      }
      // A change log at its cap, as a busy shop of 1.3 has it.
      await old.execute(
        'INSERT INTO change_log (table_name, row_uuid, op, at, device_id) '
        "SELECT 'invoices', uuid, 'I', created_at, device_id FROM invoices "
        'ORDER BY id DESC LIMIT 20000',
      );
      await old.execute(
        'INSERT INTO deleted_rows '
        '(table_name, row_uuid, row_version, deleted_at, device_id) '
        "SELECT 'invoice_items', uuid || 'x', 2, created_at, device_id "
        'FROM invoice_items LIMIT 5000',
      );
      await old.update('local_state', {'paused': 0});
      expect(await scalar(old, 'SELECT COUNT(*) FROM invoices'), invoices);
      expect(await scalar(old, 'SELECT COUNT(*) FROM invoice_items'),
          invoices * linesEach);
      expect(
        await scalar(old, 'SELECT COUNT(*) FROM invoices WHERE length(uuid) = 36'),
        invoices,
      );
      await old.close();
      final sizeBefore = File(path).lengthSync();

      final watch = Stopwatch()..start();
      final upgraded =
          await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      watch.stop();
      final db = upgraded.db;
      expect(await scalar(db, 'PRAGMA user_version'), AppDatabase.schemaVersion);
      expect(await scalar(db, 'SELECT COUNT(*) FROM invoices'), invoices);
      expect(await scalar(db, 'SELECT COUNT(*) FROM invoice_items'),
          invoices * linesEach);
      expect(await scalar(db, 'SELECT COUNT(*) FROM debt_transactions'),
          invoices ~/ 10);
      for (final table in ['invoices', 'invoice_items', 'debt_transactions']) {
        expect(
          await scalar(
            db,
            'SELECT COUNT(*) FROM "$table" '
            "WHERE typeof(uuid) != 'blob' OR length(uuid) != 16 "
            "OR device_id IS NOT '0'",
          ),
          0,
          reason: table,
        );
        expect(
          await scalar(db, 'SELECT COUNT(DISTINCT uuid) FROM "$table"'),
          await scalar(db, 'SELECT COUNT(*) FROM "$table"'),
          reason: table,
        );
      }
      // Time-ordered: the ids of the invoices sort the way their dates do.
      expect(
        await scalar(
          db,
          'SELECT COUNT(*) FROM invoices a JOIN invoices b ON b.id = a.id + 1 '
          'WHERE substr(b.uuid, 1, 6) < substr(a.uuid, 1, 6)',
        ),
        0,
      );
      expect(await scalar(db, 'SELECT COUNT(*) FROM change_log'), 0);
      expect(await scalar(db, 'SELECT COUNT(*) FROM deleted_rows'), 0);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      final sizeAfter = File(path).lengthSync();
      await db.execute('VACUUM');
      final sizeVacuumed = File(path).lengthSync();
      await upgraded.close();

      String mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
      // ignore: avoid_print
      print('PERF  migration 13 → 14, $invoices invoices + '
          '${invoices * linesEach} lines: ${watch.elapsedMilliseconds} ms');
      // ignore: avoid_print
      print('PERF  file: ${mb(sizeBefore)} before, ${mb(sizeAfter)} after, '
          '${mb(sizeVacuumed)} after VACUUM');
      // Loose on purpose: a statement that walks the table once per row
      // shows up as minutes.
      expect(watch.elapsed, lessThan(const Duration(minutes: 2)));
    },
    tags: 'slow',
    skip: Platform.environment['SOUQI_PERF'] == '1'
        ? null
        : 'set SOUQI_PERF=1 to run',
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
