import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/format/document_number.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v15.dart';
import 'package:souqi/data/db/migrations/migration_v17.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/shift_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/hub_only.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'stock_rows.dart';

/// THE GROUND THE MULTI-DEVICE SYNC STANDS ON (schema 14), rule by rule, on
/// the database itself:
///
/// (a) a link cleared by its parent's delete is no change of the child;
/// (b) an update that changes nothing that counts is no change, and a real
///     one says which columns it changed;
/// (c) a setting belongs to the shop, to the device or to its printer, and
///     only the shop's are logged;
/// (d) `local_state.ro_mask` closes a table to this device, in the
///     database;
/// (e) in a shop with several devices a card code has one owner;
/// (f) a stored document number is device × 10⁹ + its number in the series;
/// (g) every stamp is in shop time.

/// Rows to hang other rows on, and a new valid row of any synchronisable
/// table on demand.
class _World {
  _World(this.db);

  final Database db;
  var _n = 0;

  late int unit;
  late int product;
  late int package;
  late int customer;
  late int invoice;
  late int item;
  late int returnDoc;
  late int cardProduct;
  late int batch;
  late int shift;
  late int run;
  late int cashierRole;

  int _next() => ++_n;

  Future<void> build() async {
    final device = '${(await SyncRepository(db).identity())!.deviceNo}';
    unit = await insertUnit(db);
    product = await insertProduct(db, name: 'Base tea', unitId: unit);
    package = await db.insert('product_packages', {
      'product_id': product,
      'unit_id': unit,
      'factor_thousandths': 12000,
      'round_price': 0,
      'sort_order': 0,
      'created_at': 1,
    });
    customer = await insertCustomer(db, name: 'Base customer');
    invoice = await insertInvoice(db, invoiceNo: 500);
    item = await insertInvoiceItem(db,
        invoiceId: invoice, productId: product, name: 'Base tea');
    returnDoc = await db.insert('invoice_returns', returnRow(invoice, 500));
    cardProduct = await insertProduct(db,
        name: 'Base card', kind: 'SERVICE', soldFromCodeStock: 1);
    batch = await insertVoucherBatch(db, productId: cardProduct);
    // An open shift of "another user" (owner_key 77): the rows the tests
    // write are not attached to it.
    shift = await db.insert('shifts', {
      'shift_no': 500,
      'owner_key': 77,
      'opened_device_id': device,
      'opened_at': 1000,
      'base_currency_code': 'SYP',
    });
    run = await db.insert('archive_runs', _runRow('base'));
    cashierRole = (await db.query('roles',
            where: "preset_key = 'CASHIER'", columns: ['id']))
        .single['id']! as int;
  }

  Map<String, Object?> returnRow(int invoiceId, int no) => {
        'return_no': no,
        'invoice_id': invoiceId,
        'invoice_no': 500,
        'created_at': 2000,
        'currency_code': 'SYP',
        'base_currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'refund_minor': 100,
        'refund_base_minor': 100,
        'refund_method': 'CASH',
        'cash_minor': 100,
      };

  static Map<String, Object?> _runRow(String label) => {
        'created_at': 3000,
        'range_from': 1,
        'range_to': 2,
        'label': label,
        'file_name': '$label.souqiarchive',
      };

  Future<int> newInvoice() => insertInvoice(db, invoiceNo: 7000 + _next());

  Future<int> newAccount({int? defaultProductId}) {
    final n = _next();
    return db.insert('customer_accounts', {
      'customer_id': customer,
      'account_number': 'Z-$n',
      'account_number_norm': 'z$n',
      'default_product_id': defaultProductId,
      'created_at': 1,
    });
  }

  Future<int> newShift() async {
    final n = _next();
    return db.insert('shifts', {
      'shift_no': 600 + n,
      'owner_key': 1000 + n,
      'opened_device_id':
          '${(await SyncRepository(db).identity())?.deviceNo ?? 0}',
      'opened_at': 1000,
      'base_currency_code': 'SYP',
    });
  }

  /// A new row of [table] — with whatever new parents it needs, so that it
  /// can be made any number of times; its rowid.
  ///
  /// (`price_levels` is five fixed slots, all seeded: the fifth is taken
  /// out silently and put in again.)
  Future<int> insert(String table) async {
    final n = _next();
    switch (table) {
      case 'settings':
        return db.insert(
            'settings', {'key': 'zz_shop_$n', 'value': 'a', 'updated_at': 1});
      case 'currencies':
        return db.insert('currencies', {
          'code': 'Q$n',
          'name_ar': 'عملة',
          'name_en': 'Coin $n',
          'decimal_places': 2,
          'rate_num': 1,
          'rate_den': 1,
        });
      case 'units':
        return insertUnit(db);
      case 'products':
        return insertProduct(db, name: 'Zed $n');
      case 'product_packages':
        return db.insert('product_packages', {
          'product_id': await insertProduct(db, name: 'Packed $n'),
          'unit_id': unit,
          'factor_thousandths': 24000,
          'round_price': 0,
          'sort_order': 1,
          'created_at': 1,
        });
      case 'price_levels':
        await db.update('local_state', {'paused': 1});
        await db.delete('price_levels', where: 'id = 5');
        await db.update('local_state', {'paused': 0});
        return db.insert('price_levels', {
          'id': 5,
          'name_ar': 'خامس',
          'name_en': 'Fifth',
          'is_active': 0,
          'sort_order': 4,
        });
      case 'product_level_prices':
        return db.insert('product_level_prices', {
          'product_id': await insertProduct(db, name: 'Levelled $n'),
          'level_id': 2,
          'price_minor': 900,
        });
      case 'package_level_prices':
        return db.insert('package_level_prices', {
          'package_id': await insert('product_packages'),
          'level_id': 2,
          'price_minor': 9000,
        });
      case 'customers':
        return insertCustomer(db, name: 'Zaid $n');
      case 'customer_accounts':
        return newAccount();
      case 'customer_prices':
        return db.insert('customer_prices', {
          'customer_id': customer,
          'product_id': await insertProduct(db, name: 'Special $n'),
          'package_id': 0,
          'price_minor': 800,
          'updated_at': 1,
        });
      case 'roles':
        return db.insert('roles', {'name': 'Stock keeper $n'});
      case 'users':
        return db.insert('users', {'name': 'Zaki $n', 'role_id': cashierRole});
      case 'shifts':
        return newShift();
      case 'shift_cash':
        return db.insert('shift_cash', {
          'shift_id': await newShift(),
          'currency_code': 'USD',
          'opening_minor': 500,
        });
      case 'cash_movements':
        return db.insert('cash_movements', {
          'shift_id': shift,
          'kind': 'IN',
          'amount_minor': 500,
          'currency_code': 'SYP',
          'reason': 'change',
          'created_at': 1500,
        });
      case 'invoices':
        return newInvoice();
      case 'invoice_items':
        return insertInvoiceItem(db,
            invoiceId: invoice, name: 'Zed', sortOrder: n);
      case 'invoice_returns':
        return db.insert('invoice_returns', returnRow(invoice, 900 + n));
      case 'invoice_return_items':
        return db.insert('invoice_return_items', {
          'return_id': returnDoc,
          'invoice_item_id': await insertInvoiceItem(db,
              invoiceId: invoice, name: 'Returned', sortOrder: n),
          'product_name': 'Base tea',
          'product_name_norm': 'base tea',
          'kind': 'GOODS',
          'qty_thousandths': 1000,
          'gross_minor': 100,
          'refund_minor': 100,
        });
      case 'voucher_batches':
        return insertVoucherBatch(db, productId: cardProduct);
      case 'voucher_codes':
        return insertVoucherCode(db,
            productId: cardProduct, batchId: batch, codeHash: 'zz-$n');
      case 'debt_transactions':
        return db.insert('debt_transactions', {
          'customer_id': customer,
          'type': 'DEBT',
          'direction': 1,
          'amount_base_minor': 700,
          'invoice_id': invoice,
          'invoice_no': 500,
          'created_at': 5000,
          'recorded_at': 5000,
        });
      case 'expense_categories':
        return db
            .insert('expense_categories', {'name': 'Misc $n', 'created_at': 1});
      case 'recurring_expenses':
        return db.insert('recurring_expenses', {
          'category_id': 1,
          'amount_minor': 300,
          'currency_code': 'SYP',
          'day_of_month': 1,
          'start_month': '2026-01',
          'created_at': 1,
        });
      case 'expenses':
        return db.insert('expenses', expenseRow());
      case 'archive_runs':
        return db.insert('archive_runs', _runRow('zz$n'));
      case 'archived_days':
        return db
            .insert('archived_days', {'archive_id': run, 'day_start': 86400 * n});
      case 'devices':
        return db.insert('devices', {
          'device_no': 100 + n,
          'install_id': 'zz-$n',
          'paired_at': 1,
        });
      case 'audit_log':
        return db.insert('audit_log', {'created_at': 6000, 'action': 'ZZ'});
    }
    if (MigrationV15.newTables.contains(table) ||
        MigrationV17.newTables.contains(table) ||
        MigrationV18.newTables.contains(table)) {
      return insertStockRow(db, table);
    }
    throw ArgumentError.value(table, 'table', 'no row for this table');
  }

  Map<String, Object?> expenseRow({int? recurringId}) => {
        'category_id': 1,
        'amount_minor': 300,
        'currency_code': 'SYP',
        'rate_num': 1,
        'rate_den': 1,
        'amount_base_minor': 300,
        'spent_at': 4000,
        'recurring_id': recurringId,
        'recurring_month': recurringId == null ? null : '2026-0${_next() % 9 + 1}',
        'created_at': 4000,
        'updated_at': 4000,
      };

  /// A change the database accepts on a row of each table: column → value.
  static const Map<String, (String, Object?)> change = {
    ...stockRowChange,
    'settings': ('value', 'b'),
    'currencies': ('rate_num', 2),
    'units': ('name_en', 'kilo'),
    'products': ('price_minor', 1234),
    'product_packages': ('sort_order', 2),
    'price_levels': ('name_en', 'V'),
    'product_level_prices': ('price_minor', 950),
    'package_level_prices': ('price_minor', 9500),
    'customers': ('notes', 'pays on Fridays'),
    'customer_accounts': ('label', 'home'),
    'customer_prices': ('price_minor', 850),
    'roles': ('discount_max_bp', 500),
    'users': ('initials', 'ZK'),
    'shifts': ('note', 'till 2'),
    'shift_cash': ('opening_minor', 700),
    // Cash that moved is never edited; who moved it may be filled in once.
    'cash_movements': ('user_name', 'Sami'),
    'invoices': ('note', 'gift'),
    'invoice_items': ('sort_order', 99),
    'invoice_returns': ('reason', 'damaged'),
    'invoice_return_items': ('unit_name', 'kg'),
    'voucher_batches': ('note', 'from the agent'),
    'voucher_codes': ('serial', 'S-1'),
    // The ledger: a link may be cleared, nothing else may change.
    'debt_transactions': ('invoice_id', null),
    'expense_categories': ('sort_order', 9),
    'recurring_expenses': ('note', 'rent'),
    'expenses': ('note', 'taxi'),
    'archive_runs': ('completed_at', 3500),
    'archived_days': ('invoice_count', 3),
    'devices': ('name', 'Counter 2'),
    'audit_log': ('details', '{"a":1}'),
  };

  /// The tables whose rows the database never lets go, whoever asks
  /// (users, shifts and their cash, the ledger).
  static final Set<String> neverDeleted = {
    ...stockNeverDeleted.keys,
    'users',
    'shifts',
    'shift_cash',
    'cash_movements',
    'debt_transactions',
    'audit_log',
  };

  /// A line of the activity log is never edited (app 2.0.4).
  static const Set<String> neverChanged = {'audit_log'};
}

/// A child row whose [column] points at a parent that can be deleted.
typedef _Link = ({String parent, int parentId, int childId});

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late SyncRepository sync;
  late _World world;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    sync = SyncRepository(db);
    world = _World(db);
  });

  tearDown(() => appDb.close());

  int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  Future<Map<String, Object?>> rowOf(String table, int rowid) async =>
      (await db.rawQuery('SELECT * FROM "$table" WHERE rowid = ?', [rowid]))
          .single;

  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT COUNT(*) AS n FROM "$table"')).first['n']!
          as int;

  Future<int> bitOf(String table, String column) async {
    final index = (await SyncSchema.mergeColumns(db, table)).indexOf(column);
    expect(index, isNonNegative, reason: '$table.$column is a merge column');
    return 1 << SyncSchema.columnBit(index);
  }

  Future<List<ChangeLogEntry>> linesAfter(int seq) =>
      sync.changes(afterSeq: seq);

  Future<void> setState(Map<String, Object?> values) =>
      db.update('local_state', values, where: 'id = 1');

  Matcher refusedWith(String error) => throwsA(
        isA<DatabaseException>()
            .having((e) => e.toString(), 'message', contains(error)),
      );

  // ---------------------------------------------------------------- (a)
  group('(a) a link cleared by its parent\'s delete', () {
    /// For every `ON DELETE SET NULL` column of a synchronisable table,
    /// "child.column" → a new child whose column points at a new parent.
    late Map<String, Future<_Link> Function()> links;

    setUp(() async {
      await world.build();
      Future<int> set(String table, int id, Map<String, Object?> values) =>
          db.update(table, values, where: 'id = ?', whereArgs: [id]);
      links = {
        'customer_accounts.default_product_id': () async {
          final parent =
              await insertProduct(db, name: 'Package', kind: 'SERVICE');
          return (
            parent: 'products',
            parentId: parent,
            childId: await world.newAccount(defaultProductId: parent),
          );
        },
        'customers.price_level_id': () async {
          final child = await insertCustomer(db, name: 'Wholesale buyer');
          await set('customers', child, {'price_level_id': 5});
          return (parent: 'price_levels', parentId: 5, childId: child);
        },
        'invoices.customer_id': () async {
          final parent = await insertCustomer(db, name: 'Walk-in');
          final child = await world.newInvoice();
          await set('invoices', child, {'customer_id': parent});
          return (parent: 'customers', parentId: parent, childId: child);
        },
        'invoices.account_id': () async {
          final parent = await world.newAccount();
          final child = await world.newInvoice();
          await set('invoices', child, {'account_id': parent});
          return (parent: 'customer_accounts', parentId: parent, childId: child);
        },
        'invoice_items.product_id': () async {
          final parent = await insertProduct(db, name: 'Sold once');
          return (
            parent: 'products',
            parentId: parent,
            childId: await insertInvoiceItem(db,
                invoiceId: await world.newInvoice(), productId: parent),
          );
        },
        'invoice_returns.customer_id': () async {
          final parent = await insertCustomer(db, name: 'Returner');
          final invoice = await world.newInvoice();
          final child = await db.insert('invoice_returns',
              {...world.returnRow(invoice, 8000 + invoice), 'customer_id': parent});
          return (parent: 'customers', parentId: parent, childId: child);
        },
        'invoice_return_items.product_id': () async {
          final parent = await insertProduct(db, name: 'Returned once');
          final invoice = await world.newInvoice();
          final item = await insertInvoiceItem(db, invoiceId: invoice);
          final doc = await db.insert(
              'invoice_returns', world.returnRow(invoice, 8000 + invoice));
          final child = await db.insert('invoice_return_items', {
            'return_id': doc,
            'invoice_item_id': item,
            'product_id': parent,
            'product_name': 'Returned once',
            'product_name_norm': 'returned once',
            'kind': 'GOODS',
            'qty_thousandths': 1000,
            'gross_minor': 100,
            'refund_minor': 100,
          });
          return (parent: 'products', parentId: parent, childId: child);
        },
        'voucher_codes.invoice_id': () async {
          final parent = await world.newInvoice();
          final child = await world.insert('voucher_codes');
          await set('voucher_codes', child, {'invoice_id': parent});
          return (parent: 'invoices', parentId: parent, childId: child);
        },
        'voucher_codes.invoice_item_id': () async {
          final parent =
              await insertInvoiceItem(db, invoiceId: await world.newInvoice());
          final child = await world.insert('voucher_codes');
          await set('voucher_codes', child, {'invoice_item_id': parent});
          return (parent: 'invoice_items', parentId: parent, childId: child);
        },
        'debt_transactions.invoice_id': () async {
          final parent = await world.newInvoice();
          final child = await db.insert('debt_transactions', {
            'customer_id': world.customer,
            'type': 'DEBT',
            'direction': 1,
            'amount_base_minor': 700,
            'invoice_id': parent,
            'invoice_no': 7,
            'created_at': 5000,
            'recorded_at': 5000,
          });
          return (parent: 'invoices', parentId: parent, childId: child);
        },
        'debt_transactions.return_id': () async {
          final invoice = await world.newInvoice();
          final parent = await db.insert(
              'invoice_returns', world.returnRow(invoice, 8000 + invoice));
          final child = await db.insert('debt_transactions', {
            'customer_id': world.customer,
            'type': 'RETURN',
            'direction': -1,
            'amount_base_minor': 100,
            'return_id': parent,
            'return_no': 8000 + invoice,
            'invoice_id': invoice,
            'invoice_no': 7,
            'created_at': 5000,
            'recorded_at': 5000,
          });
          return (parent: 'invoice_returns', parentId: parent, childId: child);
        },
        // Stock (schema 15): a product, or a paper, that is gone.
        for (final (table, column, parent) in const [
          ('products', 'supplier_id', 'suppliers'),
          ('products', 'group_id', 'product_groups'),
          ('product_groups', 'parent_id', 'product_groups'),
          ('stocktake_lines', 'product_id', 'products'),
          ('stock_transfer_items', 'product_id', 'products'),
          ('transfer_receipt_items', 'product_id', 'products'),
          ('purchase_items', 'product_id', 'products'),
          ('purchase_items', 'package_id', 'product_packages'),
          ('purchase_order_items', 'product_id', 'products'),
          ('purchase_order_items', 'package_id', 'product_packages'),
          ('purchase_return_items', 'product_id', 'products'),
        ])
          '$table.$column': () async {
            final parentId = await world.insert(parent);
            final child = await world.insert(table);
            await set(table, child, {column: parentId});
            return (parent: parent, parentId: parentId, childId: child);
          },
        'stock_movements.product_id': () async {
          final parent = await insertProduct(db, name: 'Counted once');
          final child = await insertMovement(db,
              productId: parent, locationId: await insertLocation(db));
          return (parent: 'products', parentId: parent, childId: child);
        },
        'stock_movements.invoice_id': () async {
          final parent = await world.newInvoice();
          final child = await insertMovement(db,
              productId: world.product,
              locationId: await insertLocation(db),
              invoiceId: parent);
          return (parent: 'invoices', parentId: parent, childId: child);
        },
        'stock_movements.return_id': () async {
          final invoice = await world.newInvoice();
          final parent = await db.insert(
              'invoice_returns', world.returnRow(invoice, 8000 + invoice));
          final child = await insertMovement(db,
              productId: world.product,
              locationId: await insertLocation(db),
              type: 'RETURN',
              qty: 1000,
              returnId: parent);
          return (parent: 'invoice_returns', parentId: parent, childId: child);
        },
        'audit_log.customer_id': () async {
          final parent = await insertCustomer(db, name: 'Said once');
          return (
            parent: 'customers',
            parentId: parent,
            childId: await db.insert('audit_log', {
              'created_at': 6000,
              'action': 'ZZ',
              'customer_id': parent,
            }),
          );
        },
        'expenses.recurring_id': () async {
          final parent = await world.insert('recurring_expenses');
          return (
            parent: 'recurring_expenses',
            parentId: parent,
            childId: await db.insert(
                'expenses', world.expenseRow(recurringId: parent)),
          );
        },
      };
    });

    /// "child.column" → (parent table, parent column), as the database
    /// itself declares it.
    Future<Map<String, (String, String)>> declared() async {
      final found = <String, (String, String)>{};
      for (final table in SyncSchema.tables) {
        for (final row
            in await db.rawQuery('PRAGMA foreign_key_list("$table")')) {
          if ('${row['on_delete']}'.toUpperCase() != 'SET NULL') continue;
          found['$table.${row['from']}'] =
              (row['table']! as String, (row['to'] as String?) ?? 'id');
        }
      }
      return found;
    }

    test('the triggers know every such link the schema declares, and this '
        'file has a row for each', () async {
      final fromSchema = await declared();
      expect(fromSchema.length, greaterThanOrEqualTo(12));
      final known = <String, (String, String)>{};
      for (final table in SyncSchema.tables) {
        for (final MapEntry(key: column, value: parent)
            in (await SyncSchema.clearedByParent(db, table)).entries) {
          known['$table.$column'] = parent;
        }
      }
      expect(known, fromSchema);
      expect(links.keys.toSet(), fromSchema.keys.toSet(),
          reason: 'a new ON DELETE SET NULL link needs a case in this file');
      // Each one is a merge column of its table, and its parent is a
      // synchronisable table too: the parent's tombstone is what tells
      // another device to clear its own links.
      for (final MapEntry(key: link, value: parent) in fromSchema.entries) {
        final [table, column] = link.split('.');
        expect(await SyncSchema.mergeColumns(db, table), contains(column),
            reason: link);
        expect(SyncSchema.tables, contains(parent.$1), reason: link);
        expect(parent.$2, 'id', reason: link);
      }
    });

    test('is no change of the child: not a version, not a time, not a line '
        '— one line and one tombstone, the parent\'s', () async {
      for (final MapEntry(key: link, value: make) in links.entries) {
        final [table, column] = link.split('.');
        final made = await make();
        final before = await rowOf(table, made.childId);
        expect(before[column], made.parentId, reason: link);
        final parentUuid = SyncSchema.uuidText(
            (await rowOf(made.parent, made.parentId))['uuid']);
        final head = await sync.head();
        final tombstones = await count('deleted_rows');

        if (link == 'stock_movements.product_id') {
          // A product with movements is switched off, not deleted.
          await expectLater(
            db.delete('products', where: 'id = ?', whereArgs: [made.parentId]),
            refusedWith('a product with stock movements is never deleted'),
          );
          expect(await sync.head(), head, reason: link);
          continue;
        }
        expect(
          await db.delete(made.parent,
              where: 'id = ?', whereArgs: [made.parentId]),
          1,
          reason: link,
        );

        final after = await rowOf(table, made.childId);
        expect(after[column], isNull, reason: '$link was cleared');
        expect({...after, column: before[column]}, before,
            reason: '$link: nothing else of the child moved — not its '
                'version, its time, its device or its author');
        final lines = await linesAfter(head);
        expect(
          [for (final e in lines) '${e.table}:${e.op}:${e.rowUuid}'],
          ['${made.parent}:D:$parentUuid'],
          reason: '$link: one line, the parent\'s',
        );
        expect(await count('deleted_rows'), tombstones + 1, reason: link);
      }
    });

    test('cleared BY HAND, its parent still there, is a change like any '
        'other: a version, a line, the column\'s bit', () async {
      for (final MapEntry(key: link, value: make) in links.entries) {
        final [table, column] = link.split('.');
        final made = await make();
        final before = await rowOf(table, made.childId);
        final uuid = SyncSchema.uuidText(before['uuid']);
        final head = await sync.head();

        if (_World.neverChanged.contains(table)) {
          // A line of the activity log speaks of whom it spoke of.
          await expectLater(
            db.rawUpdate(
              'UPDATE "$table" SET "$column" = NULL WHERE id = ?',
              [made.childId],
            ),
            throwsA(isA<DatabaseException>()),
            reason: link,
          );
          continue;
        }
        expect(
          await db.rawUpdate(
            'UPDATE "$table" SET "$column" = NULL WHERE id = ?',
            [made.childId],
          ),
          1,
          reason: link,
        );

        final after = await rowOf(table, made.childId);
        expect(after[column], isNull, reason: link);
        expect(after['row_version'], (before['row_version']! as int) + 1,
            reason: link);
        final line = (await linesAfter(head)).single;
        expect('${line.table}:${line.op}:${line.rowUuid}', '$table:U:$uuid',
            reason: link);
        expect(line.cols, await bitOf(table, column), reason: link);
        // The parent is still there.
        expect(
          await db.query(made.parent,
              where: 'id = ?', whereArgs: [made.parentId]),
          hasLength(1),
          reason: link,
        );
        // Cleared again: nothing to clear, no change.
        await db.rawUpdate(
          'UPDATE "$table" SET "$column" = NULL WHERE id = ?',
          [made.childId],
        );
        expect(await sync.head(), line.seq, reason: link);
      }
    });

    test('one product with a thousand old invoice lines goes with ONE line '
        'in the log', () async {
      final product = await insertProduct(db, name: 'Discontinued');
      final invoice = await world.newInvoice();
      final batch = db.batch();
      for (var i = 0; i < 1000; i++) {
        batch.insert('invoice_items', {
          'invoice_id': invoice,
          'product_id': product,
          'sort_order': i,
          'product_name': 'Discontinued',
          'product_name_norm': 'discontinued',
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
      await batch.commit(noResult: true);
      final head = await sync.head();

      await db.delete('products', where: 'id = ?', whereArgs: [product]);

      expect(
        (await db.rawQuery(
          'SELECT COUNT(*) AS n, MAX(row_version) AS v FROM invoice_items '
          'WHERE invoice_id = ? AND product_id IS NULL',
          [invoice],
        ))
            .single,
        {'n': 1000, 'v': 1},
      );
      expect(
        (await linesAfter(head)).map((e) => '${e.table}:${e.op}'),
        ['products:D'],
      );
    });
  });

  // ---------------------------------------------------------------- (b)
  group('(b) what is a change', () {
    late int id;
    late String uuid;

    setUp(() async {
      id = await insertProduct(db, name: 'Tea');
      uuid = SyncSchema.uuidText((await rowOf('products', id))['uuid']);
    });

    Future<List<ChangeLogEntry>> mine() async => [
          for (final line in await sync.changes())
            if (line.rowUuid == uuid) line,
        ];

    test('an update that sets every column to what it holds is no change',
        () async {
      final before = await rowOf('products', id);
      expect(
        await db.rawUpdate(
          'UPDATE products SET name = name, price_minor = price_minor, '
          'code = code, unit_id = unit_id WHERE id = ?',
          [id],
        ),
        1,
      );
      expect(await db.update('products', {'name': 'Tea', 'price_minor': 1000},
          where: 'id = ?', whereArgs: [id]), 1);
      expect(await rowOf('products', id), before);
      expect((await mine()).map((e) => e.op), ['I']);
    });

    test('an update of nothing but what the triggers keep about a row is no '
        'change: no version, no line', () async {
      final before = await rowOf('products', id);
      for (final MapEntry(key: column, :value) in <String, Object?>{
        'updated_at': 5,
        'updated_by_user_id': 7,
        'created_by_user_id': 7,
        'device_id': '9',
      }.entries) {
        expect(SyncSchema.bookkeepingColumns, contains(column));
        await db.update('products', {column: value},
            where: 'id = ?', whereArgs: [id]);
        final now = await rowOf('products', id);
        expect(now[column], value, reason: '$column: the statement stands');
        expect(now['row_version'], before['row_version'], reason: column);
      }
      expect((await mine()).map((e) => e.op), ['I']);
      // `created_at` is NOT bookkeeping: it is the date of a sale, of a
      // ledger entry.
      expect(SyncSchema.bookkeepingColumns, isNot(contains('created_at')));
      await db.update('products', {'created_at': 12345},
          where: 'id = ?', whereArgs: [id]);
      expect((await rowOf('products', id))['row_version'], 2);
      expect((await mine()).last.cols, await bitOf('products', 'created_at'));
    });

    test('a real change says which columns changed — one bit a column, in '
        'the table\'s own column order — and only those', () async {
      final price = await bitOf('products', 'price_minor');
      final name = await bitOf('products', 'name');
      final favorite = await bitOf('products', 'is_favorite');
      expect({price, name, favorite}, hasLength(3));

      await db.update('products', {'price_minor': 2000},
          where: 'id = ?', whereArgs: [id]);
      expect((await mine()).last.cols, price);

      // Two columns in one statement: two bits. A third that is set to
      // what it already holds is not among them.
      await db.update(
          'products', {'name': 'Green tea', 'is_favorite': 1, 'price_minor': 2000},
          where: 'id = ?', whereArgs: [id]);
      expect((await mine()).last.cols, name | favorite);

      // NULL to a value and back: both are changes of that column.
      final code = await bitOf('products', 'code');
      await db.update('products', {'code': '77'},
          where: 'id = ?', whereArgs: [id]);
      expect((await mine()).last.cols, code);
      await db.update('products', {'code': null},
          where: 'id = ?', whereArgs: [id]);
      expect((await mine()).last.cols, code);

      // A change that also names its own time: the version moves, the time
      // is the statement's.
      await db.update('products', {'price_minor': 3000, 'updated_at': 42},
          where: 'id = ?', whereArgs: [id]);
      final row = await rowOf('products', id);
      expect(row['updated_at'], 42);
      expect(row['row_version'], 6);
      final lines = await mine();
      expect(lines.map((e) => e.op), ['I', 'U', 'U', 'U', 'U', 'U']);
      expect(lines.last.cols, price);
      expect(lines.first.cols, isNull, reason: 'an insert has no mask');
    });

    test('the bit of a column: its place among the merge columns, the last '
        'bit shared past 62 — and today no table needs to share', () async {
      expect(SyncSchema.columnBit(0), 0);
      expect(SyncSchema.columnBit(61), 61);
      expect(SyncSchema.columnBit(62), 62);
      expect(SyncSchema.columnBit(63), 62);
      expect(SyncSchema.columnBit(500), 62);
      var widest = 0;
      for (final table in SyncSchema.tables) {
        final all = [
          for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
            row['name']! as String,
        ];
        final merge = await SyncSchema.mergeColumns(db, table);
        expect(
          merge,
          [
            for (final column in all)
              if (!SyncSchema.bookkeepingColumns.contains(column)) column,
          ],
          reason: '$table: the table\'s own order, without the bookkeeping',
        );
        expect(all, containsAll(SyncSchema.columns.keys), reason: table);
        expect(merge.length, lessThanOrEqualTo(63),
            reason: '$table: every column has a bit of its own');
        if (merge.length > widest) widest = merge.length;
      }
      expect(widest, greaterThan(40), reason: 'invoices');

      // The widest table's LAST column: its bit is its own, and the mask
      // is a positive number.
      final merge = await SyncSchema.mergeColumns(db, 'invoices');
      expect(merge.length, widest);
      final invoice = await insertInvoice(db, invoiceNo: 1);
      final last = merge.last;
      expect(last, 'location_id', reason: 'the newest column');
      final place = await insertLocation(db);
      final head = await sync.head();
      await db.rawUpdate(
          'UPDATE invoices SET "$last" = ? WHERE id = ?', [place, invoice]);
      final line = (await linesAfter(head)).single;
      expect(line.table, 'invoices');
      expect(line.cols, 1 << (merge.length - 1));
      expect(line.cols, isPositive);
    });
  });

  // ---------------------------------------------------------------- (c)
  group('(c) whose a setting is', () {
    test('every key has a scope; a printer\'s is not the device\'s; what is '
        'in neither list is the shop\'s', () {
      final keys = {
        ...SettingsKeys.defaults.keys,
        ...SettingsKeys.printerKeys,
        ...SettingsKeys.deviceKeys,
        ...SettingsKeys.deviceBoundKeys,
        ...SettingsKeys.notCarriedIntoAShop,
      };
      expect(keys.length, greaterThan(100));
      for (final key in keys) {
        final scope = SettingsKeys.scopeOf(key);
        expect(
          scope,
          SettingsKeys.printerKeys.contains(key)
              ? SettingScope.printer
              : SettingsKeys.deviceKeys.contains(key)
                  ? SettingScope.device
                  : SettingScope.shop,
          reason: key,
        );
      }
      expect(
        SettingsKeys.printerKeys.intersection(SettingsKeys.deviceKeys),
        isEmpty,
      );
      // The keys that never leave a device: both lists, sorted, each once.
      expect(SettingsKeys.localKeys.toSet(),
          {...SettingsKeys.printerKeys, ...SettingsKeys.deviceKeys});
      expect(SettingsKeys.localKeys.toSet(),
          hasLength(SettingsKeys.localKeys.length));
      expect(SettingsKeys.localKeys, [...SettingsKeys.localKeys]..sort());
      // What a backup leaves out is the device's own; what a device does
      // not carry into a shop it joins is, too.
      expect(SettingsKeys.localKeys, containsAll(SettingsKeys.deviceBoundKeys));
      expect(SettingsKeys.deviceKeys,
          containsAll(SettingsKeys.notCarriedIntoAShop));
      // As the design says.
      for (final (key, scope) in [
        (SettingsKeys.shopName, SettingScope.shop),
        (SettingsKeys.baseCurrencyCode, SettingScope.shop),
        (SettingsKeys.invoiceLanguage, SettingScope.shop),
        (SettingsKeys.pinHash, SettingScope.shop),
        (SettingsKeys.headerText, SettingScope.shop),
        // Every device prints the same items layout (1.4.4).
        (SettingsKeys.invoiceItemsLayout, SettingScope.shop),
        (SettingsKeys.syncHubAbsenceDays, SettingScope.shop),
        ('a_key_of_a_later_version', SettingScope.shop),
        (SettingsKeys.appLanguage, SettingScope.device),
        (SettingsKeys.baseFontSize, SettingScope.device),
        (SettingsKeys.outputMode, SettingScope.device),
        (SettingsKeys.docFormatInvoice, SettingScope.device),
        (SettingsKeys.debtReportFolderUri, SettingScope.device),
        (SettingsKeys.pinFailedAttempts, SettingScope.device),
        (SettingsKeys.licenseCode, SettingScope.device),
        (SettingsKeys.printerMac, SettingScope.printer),
        (SettingsKeys.printerLanguages, SettingScope.printer),
        (SettingsKeys.printerOffsets, SettingScope.printer),
        (SettingsKeys.paperWidthMm, SettingScope.printer),
        (SettingsKeys.sideMarginMm, SettingScope.printer),
        (SettingsKeys.printChunkSize, SettingScope.printer),
      ]) {
        expect(SettingsKeys.scopeOf(key), scope, reason: key);
      }
    });

    test('a new database knows the keys that stay on a device', () async {
      Future<List<Object?>> stored() async => [
            for (final row in await db.query('local_setting_keys', orderBy: 'key'))
              row['key'],
          ];
      await sync.refreshLocalSettingKeys();
      expect(await stored(), SettingsKeys.localKeys);
      expect(await sync.changeCount(), 0);
    });

    test('a device\'s or a printer\'s setting is never logged — written, '
        'changed or removed; the shop\'s is, every time', () async {
      await sync.refreshLocalSettingKeys();
      final settings = SettingsRepository(db);
      Future<Map<String, Object?>?> setting(String key) async {
        final rows =
            await db.query('settings', where: 'key = ?', whereArgs: [key]);
        return rows.isEmpty ? null : rows.single;
      }

      for (final key in [
        SettingsKeys.printerMac,
        SettingsKeys.paperWidthMm,
        SettingsKeys.outputMode,
        SettingsKeys.pinFailedAttempts,
        SettingsKeys.licenseCode,
      ]) {
        expect(SettingsKeys.scopeOf(key), isNot(SettingScope.shop));
        await db.delete('settings', where: 'key = ?', whereArgs: [key]);
      }
      final head = await sync.head();
      final tombstones = await count('deleted_rows');

      for (final key in [
        SettingsKeys.printerMac,
        SettingsKeys.paperWidthMm,
        SettingsKeys.outputMode,
        SettingsKeys.pinFailedAttempts,
        SettingsKeys.licenseCode,
      ]) {
        // Written: the row is a row like any other (a uuid, version 1) —
        // it is the LOG that does not hear of it.
        await settings.setString(key, 'one');
        var row = (await setting(key))!;
        expect(row['value'], 'one', reason: key);
        expect(SyncSchema.isUuid(row['uuid']), isTrue, reason: key);
        expect(row['row_version'], 1, reason: key);
        // Changed: the triggers stand still — not even a version.
        await settings.setString(key, 'two');
        await db.rawUpdate(
            "UPDATE settings SET value = 'three' WHERE key = ?", [key]);
        row = (await setting(key))!;
        expect(row['value'], 'three', reason: key);
        expect(row['row_version'], 1, reason: key);
        expect(row['updated_by_user_id'], isNull, reason: key);
        // Removed: no tombstone.
        expect(await db.delete('settings', where: 'key = ?', whereArgs: [key]),
            1, reason: key);
      }
      expect(await linesAfter(head), isEmpty);
      expect(await count('deleted_rows'), tombstones);

      // THE SHOP'S: a line for the insert, for each change, for the delete
      // — and a tombstone that names the key.
      const key = 'zz_shop_setting';
      expect(SettingsKeys.scopeOf(key), SettingScope.shop);
      await settings.setString(key, 'one');
      await settings.setString(key, 'two');
      await settings.setString(key, 'two');
      final row = (await setting(key))!;
      expect(row['row_version'], 2);
      await db.delete('settings', where: 'key = ?', whereArgs: [key]);
      final lines = await linesAfter(head);
      expect(lines.map((e) => '${e.table}:${e.op}'),
          ['settings:I', 'settings:U', 'settings:D']);
      expect(lines.map((e) => e.rowUuid).toSet(),
          {SyncSchema.uuidText(row['uuid'])});
      expect(lines[1].cols, await bitOf('settings', 'value'));
      final tombstone = (await db.query('deleted_rows',
              where: 'row_uuid = ?', whereArgs: [row['uuid']]))
          .single;
      expect(tombstone['natural_key'], key);
      expect(tombstone['row_version'], 3);
    });

    test('it is the table `local_setting_keys` the triggers ask: a key put '
        'in it falls silent, a key taken out of it is logged', () async {
      await sync.refreshLocalSettingKeys();
      final settings = SettingsRepository(db);
      final head = await sync.head();
      await db.insert('local_setting_keys', {'key': 'zz_new_local'});
      await settings.setString('zz_new_local', 'a');
      await settings.setString('zz_new_local', 'b');
      expect(await linesAfter(head), isEmpty);

      await db.delete('local_setting_keys',
          where: 'key = ?', whereArgs: [SettingsKeys.printerName]);
      await settings.setString(SettingsKeys.printerName, 'XP-365B');
      expect((await linesAfter(head)).map((e) => '${e.table}:${e.op}'),
          ['settings:I']);

      // The app's next start puts the table right again.
      await sync.refreshLocalSettingKeys();
      await settings.setString(SettingsKeys.printerName, 'Other');
      await settings.setString('zz_new_local', 'c');
      expect((await linesAfter(head)).map((e) => '${e.table}:${e.op}'),
          ['settings:I', 'settings:U']);
    });
  });

  // ---------------------------------------------------------------- (d)
  group('(d) what a device may not write (ro_mask)', () {
    late Map<String, int> rows;

    setUp(() async {
      await world.build();
      rows = {
        for (final table in SyncSchema.tables)
          // (A fixed slot that is there: level 4.)
          table: table == 'price_levels' ? 4 : await world.insert(table),
      };
    });

    int bit(String table) => 1 << SyncSchema.tableNo[table]!;

    test('every table has a number of its own — its bit in the mask — and '
        'a client\'s mask is every table it does not write', () {
      expect(SyncSchema.tableNo.keys.toSet(), SyncSchema.tables.toSet());
      expect(SyncSchema.tableNo.values.toSet(),
          hasLength(SyncSchema.tables.length));
      for (final MapEntry(key: table, value: number)
          in SyncSchema.tableNo.entries) {
        expect(number, inInclusiveRange(1, 62), reason: table);
        expect(SyncSchema.tableOf(number), table);
      }
      expect(SyncSchema.tableOf(0), isNull);
      expect(SyncSchema.tableOf(63), isNull);
      expect(_World.change.keys.toSet(), SyncSchema.tables.toSet());

      final mask = SyncSchema.clientReadOnlyMask;
      expect(mask, isPositive);
      for (final table in SyncSchema.tables) {
        expect(
          mask & bit(table) != 0,
          !SyncSchema.clientWritable.contains(table),
          reason: table,
        );
      }
      expect(SyncSchema.tables, containsAll(SyncSchema.clientWritable));
      expect(mask & 1, 0, reason: 'no table has the number 0');
    });

    test('with its bit set a table refuses insert, update and delete with '
        '"${SyncSchema.hubOnlyError}"; with the bit of another table it '
        'takes all three', () async {
      for (final table in SyncSchema.tables) {
        final id = rows[table]!;
        final (column, value) = _World.change[table]!;
        final before = await rowOf(table, id);
        final rowCount = await count(table);
        final head = await sync.head();
        final tombstones = await count('deleted_rows');
        expect(before[column], isNot(value), reason: '$table.$column');

        // ---- CLOSED.
        await setState({'ro_mask': bit(table)});
        await expectLater(
          db.rawUpdate(
              'UPDATE "$table" SET "$column" = ? WHERE rowid = ?', [value, id]),
          _World.neverChanged.contains(table)
              ? throwsA(isA<DatabaseException>())
              : refusedWith(SyncSchema.hubOnlyError),
          reason: '$table: update',
        );
        await expectLater(
          world.insert(table),
          refusedWith(SyncSchema.hubOnlyError),
          reason: '$table: insert',
        );
        if (_World.neverDeleted.contains(table)) {
          // (Its rows are never deleted, by whoever.)
          await expectLater(
            db.rawDelete('DELETE FROM "$table" WHERE rowid = ?', [id]),
            throwsA(isA<DatabaseException>()),
            reason: '$table: delete',
          );
        } else {
          await expectLater(
            db.rawDelete('DELETE FROM "$table" WHERE rowid = ?', [id]),
            refusedWith(SyncSchema.hubOnlyError),
            reason: '$table: delete',
          );
        }
        // Nothing of it happened.
        expect(await rowOf(table, id), before, reason: table);
        expect(await count(table),
            table == 'price_levels' ? rowCount - 1 : rowCount,
            reason: table);
        // (The rows a refused insert hung itself on are other tables'.)
        expect(
          [
            for (final e in await linesAfter(head))
              if (e.table == table) e.op,
          ],
          isEmpty,
          reason: table,
        );
        expect(await count('deleted_rows'), tombstones, reason: table);
        // An update that changes nothing is nobody's business.
        expect(
          await db.rawUpdate(
            'UPDATE "$table" SET "$column" = "$column" WHERE rowid = ?',
            [id],
          ),
          1,
          reason: table,
        );
        // Reading is never refused.
        expect(await db.query(table), isNotEmpty);

        // ---- THE BIT OF ANOTHER TABLE: this one is open.
        final other = table == 'devices' ? 'units' : 'devices';
        await setState({'ro_mask': bit(other)});
        if (table == 'price_levels') {
          // (The slot the refused insert left empty.)
          await db.insert('price_levels', {
            'id': 5,
            'name_ar': 'خامس',
            'name_en': 'Fifth',
            'is_active': 0,
            'sort_order': 4,
          });
        } else {
          await world.insert(table);
        }
        if (_World.neverChanged.contains(table)) {
          await setState({'ro_mask': 0});
          continue;
        }
        expect(
          await db.rawUpdate(
              'UPDATE "$table" SET "$column" = ? WHERE rowid = ?', [value, id]),
          1,
          reason: table,
        );
        expect((await rowOf(table, id))['row_version'],
            (before['row_version']! as int) + 1,
            reason: table);
        final uuid = SyncSchema.uuidText(before['uuid']);
        if (!_World.neverDeleted.contains(table)) {
          expect(
            await db.rawDelete('DELETE FROM "$table" WHERE rowid = ?', [id]),
            1,
            reason: table,
          );
        }
        expect(
          [
            for (final e in await linesAfter(head))
              if (e.table == table && e.rowUuid == uuid) e.op,
          ],
          _World.neverDeleted.contains(table) ? ['U'] : ['U', 'D'],
          reason: table,
        );
        await setState({'ro_mask': 0});
      }
    });

    test('a client of 1.4a: its sales, their returns and its audit lines '
        'are its own; everything else is the Hub\'s', () async {
      await setState({
        'role': 'C',
        'device_no': 1,
        'ro_mask': SyncSchema.clientReadOnlyMask,
      });
      for (final table in SyncSchema.tables) {
        if (SyncSchema.clientWritable.contains(table)) {
          final id = await world.insert(table);
          expect((await rowOf(table, id))['device_id'], '1', reason: table);
        } else {
          await expectLater(
            world.insert(table),
            refusedWith(SyncSchema.hubOnlyError),
            reason: table,
          );
        }
      }
    });

    test('what applies another device\'s rows writes with the triggers '
        'standing still — and is not refused', () async {
      final all = SyncSchema.tables.fold<int>(0, (m, t) => m | bit(t));
      await setState({'ro_mask': all});
      await expectLater(
          world.insert('products'), refusedWith(SyncSchema.hubOnlyError));
      final head = await sync.head();

      await setState({'paused': 1});
      for (final table in SyncSchema.tables) {
        if (table == 'price_levels') continue;
        final id = await world.insert(table);
        final (column, value) = _World.change[table]!;
        expect(
          await db.rawUpdate(
              'UPDATE "$table" SET "$column" = ? WHERE rowid = ?', [value, id]),
          1,
          reason: table,
        );
      }
      expect(
        await db.delete('products',
            where: 'id = ?', whereArgs: [rows['products']]),
        1,
      );
      await setState({'paused': 0});

      // …and none of it is a change made here.
      expect(await linesAfter(head), isEmpty);
      await expectLater(
          world.insert('products'), refusedWith(SyncSchema.hubOnlyError));
    });

    test('settings: the shop\'s are closed, the device\'s own and its '
        'printer\'s stay open', () async {
      await sync.refreshLocalSettingKeys();
      final settings = SettingsRepository(db);
      await settings.setString(SettingsKeys.shopName, 'Al-Baraka');
      await settings.setString(SettingsKeys.printerMac, 'AA:BB');
      final head = await sync.head();
      await setState({'ro_mask': bit('settings')});

      // The shop's, in the database itself: no new key, no new value, no
      // removal.
      await expectLater(
        db.insert('settings',
            {'key': 'zz_shop_new', 'value': 'a', 'updated_at': 1}),
        refusedWith(SyncSchema.hubOnlyError),
      );
      await expectLater(
        db.update('settings', {'value': 'Mine now'},
            where: 'key = ?', whereArgs: [SettingsKeys.shopName]),
        refusedWith(SyncSchema.hubOnlyError),
      );
      await expectLater(
        db.delete('settings',
            where: 'key = ?', whereArgs: [SettingsKeys.shopName]),
        refusedWith(SyncSchema.hubOnlyError),
      );
      // …and through the repository, which says it in words a screen can
      // show: the same refusal, typed.
      expect(hubOnlyDatabaseError, SyncSchema.hubOnlyError);
      await expectLater(settings.setString(SettingsKeys.shopName, 'Mine now'),
          throwsA(isA<HubOnlyException>()));
      await expectLater(settings.setString('zz_shop_new', 'a'),
          throwsA(isA<HubOnlyException>()));
      expect(await settings.getString(SettingsKeys.shopName), 'Al-Baraka');
      expect(await settings.getStringOrNull('zz_shop_new'), isNull);
      // The same value again is no write at all.
      await settings.setString(SettingsKeys.shopName, 'Al-Baraka');
      // Several at once (a settings page saved whole): this device's keys
      // are saved, and the shop's one that changed is refused.
      await expectLater(
        settings.setMany({
          SettingsKeys.shopName: 'Mine now',
          SettingsKeys.appLanguage: 'tr',
        }),
        throwsA(isA<HubOnlyException>()),
      );
      expect(await settings.getString(SettingsKeys.shopName), 'Al-Baraka');
      expect(await settings.getString(SettingsKeys.appLanguage), 'tr');

      // This device's and its printer's: written, changed, removed.
      for (final key in [
        SettingsKeys.printerMac,
        SettingsKeys.printerOffsets,
        SettingsKeys.appLanguage,
        SettingsKeys.outputMode,
        SettingsKeys.backupLastAt,
      ]) {
        await settings.setString(key, 'x');
        await settings.setString(key, 'y');
        expect(await settings.getString(key), 'y', reason: key);
        expect(await db.delete('settings', where: 'key = ?', whereArgs: [key]),
            1, reason: key);
      }
      expect(await linesAfter(head), isEmpty);
    });
  });

  // ---------------------------------------------------------------- (e)
  group('(e) whose a card code is', () {
    late int card;
    late int batch;
    var n = 0;

    setUp(() async {
      card = await insertProduct(db,
          name: 'Card', kind: 'SERVICE', soldFromCodeStock: 1);
      batch = await insertVoucherBatch(db, productId: card);
    });

    Future<int> code({Object? reserved = _unset}) async {
      final id = await db.insert('voucher_codes', {
        'product_id': card,
        'batch_id': batch,
        'code_cipher': Uint8List.fromList([1, 2, 3]),
        'code_hash': 'h-${++n}',
        'created_at': 1,
        if (reserved != _unset) 'reserved_device_id': reserved,
      });
      return id;
    }

    Future<Object?> ownerOf(int id) async =>
        (await rowOf('voucher_codes', id))['reserved_device_id'];

    Future<int> sell(int id) => db.update(
          'voucher_codes',
          {'status': 'SOLD', 'sold_at': 5},
          where: 'id = ?',
          whereArgs: [id],
        );

    test('loaded in a shop of one device a code is nobody\'s; in a shop '
        'with several it is this device\'s at once', () async {
      expect(await ownerOf(await code()), isNull);

      await setState({'role': 'H'});
      final hubs = await code();
      expect(await ownerOf(hubs), '0');
      expect(
        (await db.rawQuery(
            'SELECT typeof(reserved_device_id) AS t FROM voucher_codes '
            'WHERE id = ?',
            [hubs]))
            .single['t'],
        'text',
      );

      await setState({'role': 'C', 'device_no': 3});
      expect(await ownerOf(await code()), '3');
      // A code that arrives WITH its owner keeps it.
      expect(await ownerOf(await code(reserved: '0')), '0');

      await setState({'role': 'S', 'device_no': 3});
      expect(await ownerOf(await code()), isNull);
    });

    test('in a shop with several devices only its owner marks a code SOLD: '
        'another device\'s, and nobody\'s, are refused with '
        '"${SyncSchema.codeNotOwnedError}"', () async {
      final nobodys = await code();
      final others = await code(reserved: '7');
      for (final (role, deviceNo) in [('H', 0), ('C', 3)]) {
        await setState({'role': role, 'device_no': deviceNo});
        final own = await code();
        expect(await ownerOf(own), '$deviceNo');
        final head = await sync.head();

        await expectLater(
            sell(others), refusedWith(SyncSchema.codeNotOwnedError),
            reason: role);
        await expectLater(
            sell(nobodys), refusedWith(SyncSchema.codeNotOwnedError),
            reason: role);
        expect((await rowOf('voucher_codes', others))['status'], 'AVAILABLE');
        expect((await rowOf('voucher_codes', nobodys))['status'], 'AVAILABLE');
        expect(await linesAfter(head), isEmpty, reason: role);

        // Its own: sold.
        expect(await sell(own), 1, reason: role);
        expect((await rowOf('voucher_codes', own))['status'], 'SOLD');
        // Anything but a sale is not the owner's alone (voiding a code is
        // refused or allowed elsewhere — `ro_mask`, the permissions).
        expect(
          await db.update('voucher_codes', {'serial': 'S-$role'},
              where: 'id = ?', whereArgs: [others]),
          1,
          reason: role,
        );
        // A sold code that changes again (its invoice was deleted) is no
        // sale.
        expect(
          await db.update('voucher_codes', {'sold_customer_name': 'x'},
              where: 'id = ?', whereArgs: [own]),
          1,
          reason: role,
        );
      }

      // ANOTHER DEVICE'S SALE, copied here by the sync, passes: the
      // triggers stand still for it.
      await setState({'paused': 1});
      expect(await sell(others), 1);
      await setState({'paused': 0});
      expect((await rowOf('voucher_codes', others))['status'], 'SOLD');

      // A shop of one device has no such rule: nothing was ever reserved.
      await setState({'role': 'S', 'device_no': 0});
      expect(await sell(nobodys), 1);
    });

    test('the codes a sale may take (`notReservedElsewhere`): alone, '
        'nobody\'s and its own; in a shop with several devices, its own '
        'only', () async {
      final nobodys = await code();
      final zeros = await code(reserved: '0');
      final twos = await code(reserved: '2');
      final sevens = await code(reserved: '7');
      Future<List<int>> sellable() async => [
            for (final row in await db.rawQuery(
              "SELECT c.id FROM voucher_codes c WHERE c.status = 'AVAILABLE' "
              'AND ${VoucherRepository.notReservedElsewhere} ORDER BY c.id',
            ))
              row['id']! as int,
          ];

      // Standalone, device 0 (every shop that never paired).
      expect(await sellable(), [nobodys, zeros]);
      // The Hub (device 0): a code nobody owns is nobody's to sell.
      await setState({'role': 'H'});
      expect(await sellable(), [zeros]);
      // A client, device 2. Since app 1.4.2 the row alone is not enough:
      // the row's ciphertext is the Hub's, so a counter sells a code only
      // when it also holds the code's secret under its own key.
      await setState({'role': 'C', 'device_no': 2});
      expect(await sellable(), isEmpty,
          reason: 'handed the row, not yet its secret');
      await SyncStore(db).write(
        CodeLeases.cipherKey((await rowOf('voucher_codes', twos))['uuid']),
        Uint8List.fromList([1, 2, 3]),
      );
      // …and a secret alone sells nothing either (a code taken back).
      await SyncStore(db).write(
        CodeLeases.cipherKey((await rowOf('voucher_codes', sevens))['uuid']),
        Uint8List.fromList([1, 2, 3]),
      );
      expect(await sellable(), [twos]);
      // Standalone again as device 2 (a restored backup of device 2).
      await setState({'role': 'S', 'device_no': 2});
      expect(await sellable(), [nobodys, twos]);
      // A device that owns none sells none.
      await setState({'role': 'C', 'device_no': 9});
      expect(await sellable(), isEmpty);
      expect(sevens, isPositive);
    });
  });

  // ---------------------------------------------------------------- (f)
  group('(f) numbers', () {
    test('the span of a device is 10⁹, in Dart and in SQL alike; a stored '
        'number is device × span + its number in the series', () {
      expect(deviceNumberSpan, 1000000000);
      expect(SyncSchema.numberSpan, deviceNumberSpan);
      for (final (device, series) in [
        (0, 1),
        (0, 123456),
        (0, 999999999),
        (1, 1),
        (2, 7),
        (41, 999999999),
        (9000, 5),
      ]) {
        final stored = device * deviceNumberSpan + series;
        expect(seriesNumberOf(stored), series, reason: '$stored');
        expect(deviceNumberOf(stored), device, reason: '$stored');
      }
      // The first device of a shop: its numbers ARE its series numbers.
      expect(seriesNumberOf(57), 57);
      expect(deviceNumberOf(57), 0);
      // What a paper shows is the series number, with the device's prefix.
      expect(documentFileNumber(seriesNumberOf(2000000007), 'B'), 'B-7');
    });

    test('on device 2 the insert stamp keeps the series part: invoice '
        '2000000007 is number 7 of its series — returns and receipts '
        'likewise', () async {
      await world.build();
      await setState({'device_no': 2, 'number_prefix': 'B'});
      const base = 2 * deviceNumberSpan;

      final invoice = await insertInvoice(db, invoiceNo: base + 7);
      var row = await rowOf('invoices', invoice);
      expect(row['invoice_no'], 2000000007);
      expect(row['series_no'], 7);
      expect(row['series_prefix'], 'B');
      expect(row['device_id'], '2');

      final returned = await db.insert(
          'invoice_returns', world.returnRow(invoice, base + 3));
      row = await rowOf('invoice_returns', returned);
      expect(row['return_no'], 2000000003);
      expect(row['series_no'], 3);
      expect(row['series_prefix'], 'B');

      final receipt = await db.insert('debt_transactions', {
        'customer_id': world.customer,
        'type': 'PAYMENT',
        'direction': -1,
        'amount_base_minor': 700,
        'payment_method': 'CASH',
        'receipt_no': base + 5,
        'created_at': 5000,
        'recorded_at': 5000,
      });
      row = await rowOf('debt_transactions', receipt);
      expect(row['receipt_no'], 2000000005);
      expect(row['series_no'], 5);
      expect(row['series_prefix'], 'B');
      // An entry without a receipt has no number in any series.
      final debt = await db.insert('debt_transactions', {
        'customer_id': world.customer,
        'type': 'MANUAL_DEBT',
        'direction': 1,
        'amount_base_minor': 700,
        'created_at': 5000,
        'recorded_at': 5000,
      });
      expect((await rowOf('debt_transactions', debt))['series_no'], isNull);

      // A series number the insert gives itself is kept.
      final given = await db.insert('invoices', {
        ...Map.of(await rowOf('invoices', invoice))
          ..removeWhere(
              (key, _) => SyncSchema.bookkeepingColumns.contains(key)),
        'invoice_no': base + 8,
        'series_no': 4242,
      });
      expect((await rowOf('invoices', given))['series_no'], 4242);

      // Device 0: the number is the series number, as it always was.
      await setState({'device_no': 0, 'number_prefix': ''});
      final plain = await insertInvoice(db, invoiceNo: 123);
      row = await rowOf('invoices', plain);
      expect(row['series_no'], 123);
      expect(row['series_prefix'], isNull);
      expect(row['device_id'], '0');

      // What the stamps are, word for word.
      expect(SyncSchema.insertStamps['invoices']!['series_no'],
          'NEW.invoice_no % 1000000000');
      expect(SyncSchema.insertStamps['invoice_returns']!['series_no'],
          'NEW.return_no % 1000000000');
      expect(SyncSchema.insertStamps['debt_transactions']!['series_no'],
          'NEW.receipt_no % 1000000000');
    });

    test('rows written while the triggers stood still get their series '
        'number from `fillMissing`', () async {
      await setState({'device_no': 2, 'paused': 1});
      final invoice =
          await insertInvoice(db, invoiceNo: 2 * deviceNumberSpan + 41);
      await setState({'paused': 0});
      expect((await rowOf('invoices', invoice))['series_no'], isNull);
      await sync.fillMissing();
      final row = await rowOf('invoices', invoice);
      expect(row['series_no'], 41);
      expect(row['device_id'], '2');
    });

    test('a shift is opened on the device\'s NUMBER, and a sale is attached '
        'to the open shift of that device only', () async {
      // (`shifts` has no series column: a shift's number is the counter's.)
      expect(SyncSchema.insertStamps.containsKey('shifts'), isFalse);
      await setState({'device_no': 2});
      final shifts = ShiftRepository(db);
      final opened = await shifts.open();
      final row = await rowOf('shifts', opened.id);
      expect(row['opened_device_id'], '2');
      expect(row['device_id'], '2');
      expect((await shifts.current())!.id, opened.id);
      final mine = await insertInvoice(db, invoiceNo: 2 * deviceNumberSpan + 1);
      expect((await rowOf('invoices', mine))['shift_id'], opened.id);

      // The same database seen as device 3 (the Hub's copy of that shift on
      // another device): not ITS open shift.
      await setState({'device_no': 3});
      expect(await shifts.current(), isNull);
      final theirs =
          await insertInvoice(db, invoiceNo: 3 * deviceNumberSpan + 1);
      expect((await rowOf('invoices', theirs))['shift_id'], isNull);
    });

    test('"find invoice 123 of any device" has an index', () async {
      final index = (await db.rawQuery(
        "SELECT tbl_name, sql FROM sqlite_master WHERE type = 'index' "
        "AND name = 'idx_invoices_series'",
      ))
          .single;
      expect(index['tbl_name'], 'invoices');
      expect(
        (await db.rawQuery("PRAGMA index_info('idx_invoices_series')"))
            .map((c) => c['name']),
        ['series_no'],
      );
      final plan = (await db.rawQuery(
        'EXPLAIN QUERY PLAN SELECT id FROM invoices WHERE series_no = ?',
        [123],
      ))
          .map((row) => '${row['detail']}')
          .join(' | ');
      expect(plan, contains('idx_invoices_series'));

      await insertInvoice(db, invoiceNo: 123);
      await insertInvoice(db, invoiceNo: 2 * deviceNumberSpan + 123);
      await insertInvoice(db, invoiceNo: 2 * deviceNumberSpan + 124);
      expect(
        (await db.query('invoices',
                columns: ['invoice_no'],
                where: 'series_no = ?',
                whereArgs: [123],
                orderBy: 'invoice_no'))
            .map((r) => r['invoice_no']),
        [123, 2000000123],
      );
    });
  });

  // ---------------------------------------------------------------- (g)
  group('(g) shop time', () {
    test('every stamp the triggers write is this device\'s clock plus what '
        'it differs from the Hub\'s by', () async {
      for (final offset in [60000, -3600000, 0]) {
        await setState({'clock_offset_ms': offset});
        Matcher aboutNow() =>
            inInclusiveRange(nowMs() + offset - 5000, nowMs() + offset + 5000);
        final head = await sync.head();

        // A table without times of its own: the insert trigger gives both.
        final id = await insertUnit(db);
        var row = await rowOf('units', id);
        expect(row['created_at'], aboutNow(), reason: 'offset $offset');
        expect(row['updated_at'], aboutNow(), reason: 'offset $offset');
        expect(
          SyncSchema.uuidTime(row['uuid']! as Uint8List).millisecondsSinceEpoch,
          aboutNow(),
          reason: 'the time in the uuid, offset $offset',
        );

        // An update moves `updated_at` — to shop time.
        await db.update('units', {'updated_at': 5},
            where: 'id = ?', whereArgs: [id]);
        await db.update('units', {'name_en': 'kilo $offset'},
            where: 'id = ?', whereArgs: [id]);
        row = await rowOf('units', id);
        expect(row['updated_at'], aboutNow(), reason: 'offset $offset');

        // A delete: the tombstone.
        await db.delete('units', where: 'id = ?', whereArgs: [id]);
        final tombstone = (await db.query('deleted_rows',
                where: 'row_uuid = ?', whereArgs: [row['uuid']]))
            .single;
        expect(tombstone['deleted_at'], aboutNow(), reason: 'offset $offset');

        // And every line of the log.
        final lines = await linesAfter(head);
        expect(lines.map((e) => e.op), ['I', 'U', 'D']);
        for (final line in lines) {
          expect(line.at.millisecondsSinceEpoch, aboutNow(),
              reason: '${line.op}, offset $offset');
        }
      }
    });

    test('the SQL of "now" is the clock, to the second', () async {
      final sql = (await db.rawQuery(
        'SELECT ${SyncSchema.nowSql} AS device, ${SyncSchema.shopNowSql} AS shop',
      ))
          .single;
      expect(sql['device'], inInclusiveRange(nowMs() - 2000, nowMs() + 2000));
      expect(sql['shop'], sql['device']);
      await setState({'clock_offset_ms': 90000});
      final shop = (await db
              .rawQuery('SELECT ${SyncSchema.shopNowSql} AS shop'))
          .single['shop']! as int;
      expect(shop, inInclusiveRange(nowMs() + 88000, nowMs() + 92000));
    });
  });
}

/// "No value given" for an argument whose null means NULL.
const Object _unset = Object();
