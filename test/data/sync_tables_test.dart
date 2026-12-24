import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/migrations/migration_v15.dart';
import 'package:souqi/data/db/migrations/migration_v17.dart';
import 'package:souqi/data/db/migrations/migration_v18.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/pin_repository.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/user_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db_test_utils.dart';
import 'stock_rows.dart';

/// THE SYNC COLUMNS, THE CHANGE LOG AND THE TOMBSTONES ON EVERY TABLE
/// (app 1.3.0). One case per table of [SyncSchema.tables]: a minimal valid
/// row is inserted, changed and — where the database lets a row go —
/// deleted, and each step must leave exactly what `SyncSchema` promises.
///
/// A table that is added to [SyncSchema.tables] without a case here fails
/// the first test.

/// The rows the cases hang their own row on.
class _Base {
  late int unit;
  late int secondUnit;
  late int product;
  late int package;
  late int customer;
  late int invoice;
  late int item;
  late int returnDoc;
  late int batch;
  late int shift;
  late int run;
  late int cashierRole;
  /// This device's number, as a row's `device_id` holds it.
  late String deviceId;

  static Future<_Base> make(Database db) async {
    final b = _Base();
    b.deviceId = '${(await SyncRepository(db).identity())!.deviceNo}';
    b.unit = await insertUnit(db);
    b.secondUnit = await insertUnit(db);
    b.product = await insertProduct(db, name: 'Base tea', unitId: b.unit);
    b.package = await db.insert('product_packages', {
      'product_id': b.product,
      'unit_id': b.unit,
      'factor_thousandths': 12000,
      'round_price': 0,
      'sort_order': 0,
      'created_at': 1,
    });
    b.customer = await insertCustomer(db, name: 'Base customer');
    b.invoice = await insertInvoice(db, invoiceNo: 500);
    b.item = await insertInvoiceItem(db,
        invoiceId: b.invoice, productId: b.product, name: 'Base tea');
    b.returnDoc = await db.insert('invoice_returns', _returnRow(b, 500));
    final card = await insertProduct(db,
        name: 'Base card', kind: 'SERVICE', soldFromCodeStock: 1);
    b.batch = await insertVoucherBatch(db, productId: card);
    b.cardProduct = card;
    // An open shift of "another user" (owner_key 77): the rows the cases
    // write are not attached to it.
    b.shift = await db.insert('shifts', {
      'shift_no': 500,
      'owner_key': 77,
      'opened_device_id': b.deviceId,
      'opened_at': 1000,
      'base_currency_code': 'SYP',
    });
    b.run = await db.insert('archive_runs', _runRow('base'));
    b.cashierRole = (await db.query('roles',
            where: "preset_key = 'CASHIER'", columns: ['id']))
        .single['id']! as int;
    return b;
  }

  late int cardProduct;
}

Map<String, Object?> _returnRow(_Base b, int no) => {
      'return_no': no,
      'invoice_id': b.invoice,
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

Map<String, Object?> _runRow(String label) => {
      'created_at': 3000,
      'range_from': 1,
      'range_to': 2,
      'label': label,
      'file_name': '$label.souqiarchive',
    };

Map<String, Object?> _expenseRow() => {
      'category_id': 1,
      'amount_minor': 300,
      'currency_code': 'SYP',
      'rate_num': 1,
      'rate_den': 1,
      'amount_base_minor': 300,
      'spent_at': 4000,
      'created_at': 4000,
      'updated_at': 4000,
    };

enum _Delete {
  /// The row goes and leaves a tombstone.
  allowed,

  /// The database itself refuses (users, shifts and their cash, the ledger).
  refused,
}

class _Case {
  const _Case(
    this.insert,
    this.change, {
    this.delete = _Delete.allowed,
    this.changeRefused,
    this.why,
  });

  /// Inserts one row; returns its rowid.
  final Future<int> Function(Database db, _Base b) insert;

  /// A change the database accepts.
  final Map<String, Object?>? change;

  /// A change the database refuses (null = none to try).
  final Map<String, Object?>? changeRefused;
  final _Delete delete;

  /// Why a row of this table is never deleted.
  final String? why;
}

final Map<String, _Case> _cases = {
  'settings': _Case(
    (db, b) => db.insert(
        'settings', {'key': 'zz_test', 'value': 'a', 'updated_at': 1}),
    {'value': 'b'},
  ),
  'currencies': _Case(
    (db, b) => db.insert('currencies', {
      'code': 'EUR',
      'name_ar': 'يورو',
      'name_en': 'Euro',
      'decimal_places': 2,
      'rate_num': 1,
      'rate_den': 1,
    }),
    {'rate_num': 2},
  ),
  'units': _Case((db, b) => insertUnit(db), {'name_en': 'kilo'}),
  'products': _Case(
    (db, b) => insertProduct(db, name: 'Zed'),
    {'price_minor': 1234},
  ),
  'product_packages': _Case(
    (db, b) => db.insert('product_packages', {
      'product_id': b.product,
      'unit_id': b.secondUnit,
      'factor_thousandths': 24000,
      'round_price': 0,
      'sort_order': 1,
      'created_at': 1,
    }),
    {'sort_order': 2},
  ),
  // Five fixed slots, all seeded: the fifth is taken out (silently) and put
  // in again.
  'price_levels': _Case(
    (db, b) async {
      await SyncRepository(db)
          .paused(() => db.delete('price_levels', where: 'id = 5'));
      return db.insert('price_levels', {
        'id': 5,
        'name_ar': 'خامس',
        'name_en': 'Fifth',
        'is_active': 0,
        'sort_order': 4,
      });
    },
    {'name_en': 'V'},
  ),
  'product_level_prices': _Case(
    (db, b) => db.insert('product_level_prices',
        {'product_id': b.product, 'level_id': 2, 'price_minor': 900}),
    {'price_minor': 950},
  ),
  'package_level_prices': _Case(
    (db, b) => db.insert('package_level_prices',
        {'package_id': b.package, 'level_id': 2, 'price_minor': 9000}),
    {'price_minor': 9500},
  ),
  'customers': _Case(
    (db, b) => insertCustomer(db, name: 'Zaid'),
    {'notes': 'pays on Fridays'},
  ),
  'customer_accounts': _Case(
    (db, b) => db.insert('customer_accounts', {
      'customer_id': b.customer,
      'account_number': 'Z-1',
      'account_number_norm': 'z1',
      'created_at': 1,
    }),
    {'label': 'home'},
  ),
  'customer_prices': _Case(
    (db, b) => db.insert('customer_prices', {
      'customer_id': b.customer,
      'product_id': b.product,
      'package_id': 0,
      'price_minor': 800,
      'updated_at': 1,
    }),
    {'price_minor': 850},
  ),
  'roles': _Case(
    (db, b) => db.insert('roles', {'name': 'Stock keeper'}),
    {'discount_max_bp': 500},
  ),
  'users': _Case(
    (db, b) => db.insert('users', {'name': 'Zaki', 'role_id': b.cashierRole}),
    {'initials': 'ZK'},
    delete: _Delete.refused,
    why: 'a user is hidden (removed_at), never deleted',
  ),
  'shifts': _Case(
    (db, b) => db.insert('shifts', {
      'shift_no': 501,
      'owner_key': 78,
      'opened_device_id': b.deviceId,
      'opened_at': 1000,
      'base_currency_code': 'SYP',
    }),
    {'note': 'till 2'},
    delete: _Delete.refused,
    why: 'a shift is never deleted',
  ),
  'shift_cash': _Case(
    (db, b) => db.insert('shift_cash',
        {'shift_id': b.shift, 'currency_code': 'USD', 'opening_minor': 500}),
    {'opening_minor': 700},
    delete: _Delete.refused,
    why: 'a shift keeps its cash rows',
  ),
  'cash_movements': _Case(
    (db, b) => db.insert('cash_movements', {
      'shift_id': b.shift,
      'kind': 'IN',
      'amount_minor': 500,
      'currency_code': 'SYP',
      'reason': 'change',
      'created_at': 1500,
    }),
    null,
    changeRefused: {'amount_minor': 600},
    delete: _Delete.refused,
    why: 'cash that moved has moved: a correction is an entry of its own',
  ),
  'invoices': _Case(
    (db, b) => insertInvoice(db, invoiceNo: 900),
    {'note': 'gift'},
  ),
  'invoice_items': _Case(
    (db, b) => insertInvoiceItem(db,
        invoiceId: b.invoice, name: 'Zed', sortOrder: 1),
    {'sort_order': 2},
  ),
  'invoice_returns': _Case(
    (db, b) => db.insert('invoice_returns', _returnRow(b, 900)),
    {'reason': 'damaged'},
  ),
  'invoice_return_items': _Case(
    (db, b) => db.insert('invoice_return_items', {
      'return_id': b.returnDoc,
      'invoice_item_id': b.item,
      'product_name': 'Base tea',
      'product_name_norm': 'base tea',
      'kind': 'GOODS',
      'qty_thousandths': 1000,
      'gross_minor': 100,
      'refund_minor': 100,
    }),
    {'unit_name': 'kg'},
  ),
  'voucher_batches': _Case(
    (db, b) => insertVoucherBatch(db, productId: b.cardProduct),
    {'note': 'from the agent'},
  ),
  'voucher_codes': _Case(
    (db, b) => insertVoucherCode(db,
        productId: b.cardProduct, batchId: b.batch, codeHash: 'zz'),
    {'serial': 'S-1'},
  ),
  // The ledger: a link may be cleared, nothing else may change, no entry is
  // ever deleted.
  'debt_transactions': _Case(
    (db, b) => db.insert('debt_transactions', {
      'customer_id': b.customer,
      'type': 'DEBT',
      'direction': 1,
      'amount_base_minor': 700,
      'invoice_id': b.invoice,
      'invoice_no': 500,
      'created_at': 5000,
      'recorded_at': 5000,
    }),
    {'invoice_id': null},
    changeRefused: {'amount_base_minor': 1},
    delete: _Delete.refused,
    why: 'ledger entries are never deleted',
  ),
  'expense_categories': _Case(
    (db, b) =>
        db.insert('expense_categories', {'name': 'Misc', 'created_at': 1}),
    {'sort_order': 9},
  ),
  'recurring_expenses': _Case(
    (db, b) => db.insert('recurring_expenses', {
      'category_id': 1,
      'amount_minor': 300,
      'currency_code': 'SYP',
      'day_of_month': 1,
      'start_month': '2026-01',
      'created_at': 1,
    }),
    {'note': 'rent'},
  ),
  'expenses': _Case(
    (db, b) => db.insert('expenses', _expenseRow()),
    {'note': 'taxi'},
  ),
  'archive_runs': _Case(
    (db, b) => db.insert('archive_runs', _runRow('zz')),
    {'completed_at': 3500},
  ),
  'archived_days': _Case(
    (db, b) => db.insert('archived_days', {'archive_id': b.run, 'day_start': 5}),
    {'invoice_count': 3},
  ),
  'devices': _Case(
    (db, b) => db.insert('devices', {
      'device_no': 7,
      'install_id': 'zz',
      'paired_at': 1,
    }),
    {'name': 'Counter 2'},
  ),
  'audit_log': _Case(
    (db, b) => db.insert('audit_log', {'created_at': 6000, 'action': 'ZZ'}),
    null,
    changeRefused: {'details': '{"a":1}'},
    delete: _Delete.refused,
    why: 'the activity log is never deleted from',
  ),
  // Stock (schemas 15, 17 and 18, stock_rows.dart).
  for (final table in [
    ...MigrationV15.newTables,
    ...MigrationV17.newTables,
    ...MigrationV18.newTables,
  ])
    table: _Case(
      (db, b) => insertStockRow(db, table),
      {stockRowChange[table]!.$1: stockRowChange[table]!.$2},
      changeRefused: switch (stockRowChangeRefused[table]) {
        (final column, final value) => {column: value},
        null => null,
      },
      delete: stockNeverDeleted.containsKey(table)
          ? _Delete.refused
          : _Delete.allowed,
      why: stockNeverDeleted[table],
    ),
};

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase appDb;
  late Database db;
  late SyncRepository sync;

  setUp(() async {
    appDb = await openTestDb();
    db = appDb.db;
    sync = SyncRepository(db);
  });

  tearDown(() => appDb.close());

  Future<Map<String, Object?>> rowOf(String table, int rowid) async =>
      (await db.rawQuery('SELECT * FROM "$table" WHERE rowid = ?', [rowid]))
          .single;

  Future<List<String>> opsOf(String uuid) async => [
        for (final e in await sync.changes())
          if (e.rowUuid == uuid) e.op,
      ];

  Future<List<Map<String, Object?>>> tombstonesOf(String uuid) => db.query(
        'deleted_rows',
        where: 'row_uuid = ?',
        whereArgs: [SyncSchema.uuidFromText(uuid)],
      );

  int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

  test('every synchronisable table has a case, and no local table has one',
      () {
    expect(_cases.keys.toSet(), SyncSchema.tables.toSet());
    expect(
      SyncSchema.tables.toSet().intersection(SyncSchema.localTables.toSet()),
      isEmpty,
    );
  });

  test('every table of the database is either synchronisable or local',
      () async {
    final all = {
      for (final row in await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
      ))
        row['name']! as String,
    };
    expect(all, {...SyncSchema.tables, ...SyncSchema.localTables});
  });

  /// One table, one row, its whole life — signed in as [userId] or as
  /// nobody.
  Future<void> lifeOf(String table, _Base b, {int? userId}) async {
    final c = _cases[table]!;
    final started = nowMs();
    final logBefore = await sync.changeCount();

    // ---- INSERT ----------------------------------------------------------
    final rowid = await c.insert(db, b);
    var row = await rowOf(table, rowid);
    expect(SyncSchema.isUuid(row['uuid']), isTrue, reason: '$table uuid');
    expect(
      await db.rawQuery(
        'SELECT typeof(uuid) AS t, length(uuid) AS n FROM "$table" '
        'WHERE rowid = ?',
        [rowid],
      ),
      [
        {'t': 'blob', 'n': 16},
      ],
      reason: '$table: 16 bytes, stored as a blob',
    );
    final uuid = SyncSchema.uuidText(row['uuid']);
    expect(row['device_id'], b.deviceId, reason: table);
    expect(row['row_version'], 1, reason: table);
    expect(row['created_at'], isNotNull, reason: table);
    expect(row['updated_at'], isNotNull, reason: table);
    expect(row['created_by_user_id'], userId, reason: table);
    expect(row['updated_by_user_id'], isNull, reason: table);
    expect(await opsOf(uuid), ['I'], reason: table);
    final line = (await sync.changes(afterSeq: 0))
        .lastWhere((e) => e.rowUuid == uuid);
    expect(line.table, table);
    expect(line.deviceNo, 0);
    expect(line.cols, isNull, reason: '$table: an insert has no mask');
    expect(line.at.millisecondsSinceEpoch,
        inInclusiveRange(started - 2000, nowMs() + 2000),
        reason: table);
    expect(await sync.changeCount(), logBefore + 1,
        reason: '$table: one insert, one line');

    // Its timestamps are put back in time — silently — so that the change
    // below is seen to move `updated_at`.
    await sync.paused(() => db.rawUpdate(
        'UPDATE "$table" SET updated_at = 5 WHERE rowid = ?', [rowid]));
    expect((await rowOf(table, rowid))['row_version'], 1);
    expect(await opsOf(uuid), ['I'], reason: '$table: paused is silent');

    // ---- UPDATE ----------------------------------------------------------
    var version = 1;
    if (c.changeRefused != null) {
      await expectLater(
        db.rawUpdate(
          'UPDATE "$table" SET ${c.changeRefused!.keys.single} = ? '
          'WHERE rowid = ?',
          [c.changeRefused!.values.single, rowid],
        ),
        throwsA(isA<DatabaseException>()),
        reason: '$table refuses ${c.changeRefused}',
      );
      expect((await rowOf(table, rowid))['row_version'], 1);
      expect(await opsOf(uuid), ['I']);
    }
    if (c.change != null) {
      final column = c.change!.keys.single;
      final changed = await db.rawUpdate(
        'UPDATE "$table" SET $column = ? WHERE rowid = ?',
        [c.change!.values.single, rowid],
      );
      expect(changed, 1, reason: table);
      row = await rowOf(table, rowid);
      version = 2;
      expect(row[column], c.change!.values.single, reason: table);
      expect(SyncSchema.uuidText(row['uuid']), uuid,
          reason: '$table keeps its uuid');
      expect(row['row_version'], 2, reason: table);
      expect(row['device_id'], b.deviceId, reason: table);
      expect(row['updated_at'] as int,
          inInclusiveRange(started - 2000, nowMs() + 2000),
          reason: '$table.updated_at moves');
      expect(row['created_by_user_id'], userId, reason: table);
      expect(row['updated_by_user_id'], userId, reason: table);
      expect(await opsOf(uuid), ['I', 'U'], reason: table);

      final update = (await sync.changes())
          .lastWhere((e) => e.rowUuid == uuid);
      final bit = SyncSchema.columnBit(
        (await SyncSchema.mergeColumns(db, table)).indexOf(column),
      );
      expect(update.cols, 1 << bit,
          reason: '$table: the mask names the one column that changed');

      // THE SAME STATEMENT AGAIN CHANGES NOTHING, and so it is no change:
      // no version, no line (schema 14).
      await db.rawUpdate(
        'UPDATE "$table" SET $column = ? WHERE rowid = ?',
        [c.change!.values.single, rowid],
      );
      expect((await rowOf(table, rowid))['row_version'], 2, reason: table);
      expect(await opsOf(uuid), ['I', 'U'], reason: table);
    }

    // ---- DELETE ----------------------------------------------------------
    switch (c.delete) {
      case _Delete.refused:
        expect(c.why, isNotNull);
        await expectLater(
          db.rawDelete('DELETE FROM "$table" WHERE rowid = ?', [rowid]),
          throwsA(isA<DatabaseException>()),
          reason: '$table: ${c.why}',
        );
        expect(SyncSchema.uuidText((await rowOf(table, rowid))['uuid']), uuid);
        expect(await tombstonesOf(uuid), isEmpty, reason: table);
        expect((await opsOf(uuid)).contains('D'), isFalse, reason: table);
      case _Delete.allowed:
        expect(
          await db.rawDelete('DELETE FROM "$table" WHERE rowid = ?', [rowid]),
          1,
          reason: table,
        );
        final tombstone = (await tombstonesOf(uuid)).single;
        expect(SyncSchema.tableOf(tombstone['tbl']! as int), table);
        expect(tombstone['row_version'], version + 1, reason: table);
        expect(tombstone['device_no'], 0, reason: table);
        expect(tombstone['deleted_by_user_id'], userId, reason: table);
        expect(tombstone['deleted_at'] as int,
            inInclusiveRange(started - 2000, nowMs() + 2000));
        expect((await opsOf(uuid)).last, 'D', reason: table);
        expect((await opsOf(uuid)).where((op) => op == 'D'), hasLength(1));
    }
  }

  group('a row\'s whole life, table by table', () {
    for (final table in SyncSchema.tables) {
      test('$table — in a shop without users', () async {
        final b = await _Base.make(db);
        expect(await sync.currentUserId(), isNull);
        await lifeOf(table, b);
      });
    }

    test('all of them again with a user signed in: created_by, updated_by '
        'and deleted_by are that user', () async {
      final users = UserRepository(db);
      await PinRepository(SettingsRepository(db)).set('1234');
      await users.createPrimaryOwner(name: 'Tarek');
      final cashier = await users.createUser(
        name: 'Sami',
        roleId: (await users.roles())
            .firstWhere((r) => r.presetKey == 'CASHIER')
            .id!,
        pin: '5678',
      );
      // The base rows are the shop's, written before anyone signed in.
      final b = await _Base.make(db);
      await sync.setCurrentUser(cashier.id);
      for (final table in SyncSchema.tables) {
        await lifeOf(table, b, userId: cashier.id);
      }
      // Signed out again: nobody's.
      await sync.setCurrentUser(null);
      final id = await insertProduct(db, name: 'Nobody\'s');
      expect((await rowOf('products', id))['created_by_user_id'], isNull);
    });
  });

  group('what the database refuses to delete', () {
    test('a preset role stays; the shop\'s own role goes', () async {
      for (final key in ['OWNER', 'MANAGER', 'CASHIER']) {
        await expectLater(
          db.delete('roles', where: 'preset_key = ?', whereArgs: [key]),
          throwsA(isA<DatabaseException>()),
        );
      }
      expect(await db.query('roles'), hasLength(3));
      expect(await db.query('deleted_rows'), isEmpty);
    });

    test('a closed shift: neither it, nor its cash, nor a change of them',
        () async {
      final b = await _Base.make(db);
      final cash = await db.insert('shift_cash',
          {'shift_id': b.shift, 'currency_code': 'SYP', 'opening_minor': 10});
      await db.update('shifts', {'closed_at': 2000},
          where: 'id = ?', whereArgs: [b.shift]);
      final version =
          (await rowOf('shifts', b.shift))['row_version']! as int;
      await expectLater(
        db.update('shifts', {'note': 'later'},
            where: 'id = ?', whereArgs: [b.shift]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.update('shift_cash', {'opening_minor': 11},
            where: 'id = ?', whereArgs: [cash]),
        throwsA(isA<DatabaseException>()),
      );
      await expectLater(
        db.delete('shifts', where: 'id = ?', whereArgs: [b.shift]),
        throwsA(isA<DatabaseException>()),
      );
      // A refused statement leaves no trace: no version, no line.
      expect((await rowOf('shifts', b.shift))['row_version'], version);
      expect(await db.query('deleted_rows'), isEmpty);
    });
  });

  group('rows that go with their parent', () {
    test('the map says what the foreign keys say: every ON DELETE CASCADE of '
        'a synchronisable table, and the special prices of a package',
        () async {
      final fromSchema = <String, Set<String>>{};
      for (final table in SyncSchema.tables) {
        for (final fk
            in await db.rawQuery('PRAGMA foreign_key_list("$table")')) {
          if ('${fk['on_delete']}'.toUpperCase() != 'CASCADE') continue;
          expect(fk['to'], 'id', reason: table);
          (fromSchema[table] ??= {}).add('${fk['table']}.${fk['from']}');
        }
      }
      // `customer_prices.package_id` is 0 for the base unit, so it cannot
      // be a foreign key: a trigger deletes the prices of a package.
      fromSchema['customer_prices']!.add('product_packages.package_id');

      final pattern = RegExp(r'FROM (\w+) p WHERE p\.id = OLD\.(\w+)');
      final fromMap = {
        for (final MapEntry(key: table, value: conditions)
            in SyncSchema.cascadeParents.entries)
          table: {
            for (final condition in conditions)
              () {
                final match = pattern.firstMatch(condition);
                expect(match, isNotNull, reason: condition);
                return '${match!.group(1)}.${match.group(2)}';
              }(),
          },
      };
      expect(fromMap, fromSchema);
      expect(
        SyncSchema.tables.toSet().containsAll(fromMap.keys),
        isTrue,
      );
      // And each delete trigger carries its conditions.
      for (final MapEntry(key: table, value: conditions)
          in SyncSchema.cascadeParents.entries) {
        final sql = (await db.rawQuery(
          'SELECT sql FROM sqlite_master WHERE name = ?',
          [SyncSchema.triggerName(table, 'ad')],
        ))
            .single['sql']! as String;
        for (final condition in conditions) {
          expect(sql, contains(condition), reason: table);
        }
      }
    });

    Future<Map<String, int>> tombstones() async => {
          for (final row in await db.rawQuery(
            'SELECT tbl, COUNT(*) AS n FROM deleted_rows GROUP BY tbl',
          ))
            SyncSchema.tableOf(row['tbl']! as int)!: row['n']! as int,
        };

    Future<int> count(String table) async =>
        (await db.rawQuery('SELECT COUNT(*) AS n FROM "$table"')).first['n']!
            as int;

    test('an invoice takes its lines, its returns and their lines along: ONE '
        'tombstone, ONE line — the ledger entry and the card code that '
        'pointed at it lose their link without that being a change of '
        'theirs', () async {
      final b = await _Base.make(db);
      await insertInvoiceItem(db, invoiceId: b.invoice, name: 'Second');
      await db.insert('invoice_return_items', {
        'return_id': b.returnDoc,
        'invoice_item_id': b.item,
        'product_name': 'Base tea',
        'product_name_norm': 'base tea',
        'kind': 'GOODS',
        'qty_thousandths': 1000,
        'gross_minor': 100,
        'refund_minor': 100,
      });
      final entry = await db.insert('debt_transactions', {
        'customer_id': b.customer,
        'type': 'DEBT',
        'direction': 1,
        'amount_base_minor': 700,
        'invoice_id': b.invoice,
        'invoice_no': 500,
        'created_at': 5000,
        'recorded_at': 5000,
      });
      final code = await insertVoucherCode(db,
          productId: b.cardProduct, batchId: b.batch, codeHash: 'sold');
      await db.update('voucher_codes', {'invoice_id': b.invoice, 'status': 'SOLD'},
          where: 'id = ?', whereArgs: [code]);
      final uuid =
          SyncSchema.uuidText((await rowOf('invoices', b.invoice))['uuid']);
      final logBefore = await sync.changeCount();

      expect(await db.delete('invoices', where: 'id = ?', whereArgs: [b.invoice]),
          1);

      expect(await count('invoice_items'), 0);
      expect(await count('invoice_returns'), 0);
      expect(await count('invoice_return_items'), 0);
      expect(await tombstones(), {'invoices': 1});
      expect(
        SyncSchema.tableOf((await tombstonesOf(uuid)).single['tbl']! as int),
        'invoices',
      );
      // ONE line: the invoice's. The links the delete cleared are what
      // every device does for itself when the tombstone reaches it — with
      // 5,000 old lines pointing at a deleted product that is one line in
      // the log, not 5,001.
      final after = (await sync.changes()).skip(logBefore).toList();
      expect(
        [for (final e in after) '${e.table}:${e.op}'],
        ['invoices:D'],
      );
      final ledger = await rowOf('debt_transactions', entry);
      expect(ledger['invoice_id'], isNull);
      expect(ledger['invoice_no'], 500);
      expect(ledger['row_version'], 1);
      expect((await rowOf('voucher_codes', code))['row_version'], 2);
    });

    test('a product takes its level prices, packages, their level prices '
        'and every special price along; a package alone takes its special '
        'prices; a level its prices; an archive run its days', () async {
      final b = await _Base.make(db);
      // (The base invoice line points at the product: SET NULL, a change.)
      final second = await db.insert('product_packages', {
        'product_id': b.product,
        'unit_id': b.secondUnit,
        'factor_thousandths': 24000,
        'round_price': 0,
        'sort_order': 1,
        'created_at': 1,
      });
      await db.insert('product_level_prices',
          {'product_id': b.product, 'level_id': 2, 'price_minor': 1});
      await db.insert('product_level_prices',
          {'product_id': b.product, 'level_id': 3, 'price_minor': 1});
      await db.insert('package_level_prices',
          {'package_id': b.package, 'level_id': 2, 'price_minor': 1});
      await db.insert('package_level_prices',
          {'package_id': second, 'level_id': 3, 'price_minor': 1});
      for (final package in [0, b.package, second]) {
        await db.insert('customer_prices', {
          'customer_id': b.customer,
          'product_id': b.product,
          'package_id': package,
          'price_minor': 1,
          'updated_at': 1,
        });
      }
      await db.insert('archived_days', {'archive_id': b.run, 'day_start': 1});
      await db.insert('archived_days', {'archive_id': b.run, 'day_start': 2});

      // A package alone: its level price and its special price go with it.
      await db.delete('product_packages', where: 'id = ?', whereArgs: [second]);
      expect(await tombstones(), {'product_packages': 1});
      expect(await count('package_level_prices'), 1);
      expect(await count('customer_prices'), 2);

      // A level: the prices set for it go with it.
      await db.delete('price_levels', where: 'id = 3');
      expect(await tombstones(), {'product_packages': 1, 'price_levels': 1});
      expect(await count('product_level_prices'), 1);

      // The product: everything of it.
      await db.delete('products', where: 'id = ?', whereArgs: [b.product]);
      expect(await count('product_packages'), 0);
      expect(await count('product_level_prices'), 0);
      expect(await count('package_level_prices'), 0);
      expect(await count('customer_prices'), 0);
      expect(await tombstones(),
          {'product_packages': 1, 'price_levels': 1, 'products': 1});

      // The archive run: its days.
      await db.delete('archive_runs', where: 'id = ?', whereArgs: [b.run]);
      expect(await count('archived_days'), 0);
      expect(await tombstones(), {
        'product_packages': 1,
        'price_levels': 1,
        'products': 1,
        'archive_runs': 1,
      });

      // A customer: the special prices made for them.
      final zaid = await insertCustomer(db, name: 'Zaid');
      final sugar = await insertProduct(db, name: 'Sugar');
      await db.insert('customer_prices', {
        'customer_id': zaid,
        'product_id': sugar,
        'package_id': 0,
        'price_minor': 1,
        'updated_at': 1,
      });
      await db.delete('customers', where: 'id = ?', whereArgs: [zaid]);
      expect(await count('customer_prices'), 0);
      expect((await tombstones())['customers'], 1);
      expect((await tombstones()).containsKey('customer_prices'), isFalse);
    });
  });

  group('standing still', () {
    test('paused() writes no uuid, no version, no line and no tombstone; '
        'fillMissing() gives the rows their identity afterwards', () async {
      final logBefore = await sync.changeCount();
      late int product;
      late int invoice;
      late int gone;
      await sync.paused(() async {
        product = await insertProduct(db, name: 'Silent');
        invoice = await insertInvoice(db, invoiceNo: 41);
        gone = await insertProduct(db, name: 'Gone');
        await db.update('products', {'price_minor': 5},
            where: 'id = ?', whereArgs: [product]);
        await db.delete('products', where: 'id = ?', whereArgs: [gone]);
      });
      expect(await sync.changeCount(), logBefore);
      expect(await db.query('deleted_rows'), isEmpty);
      var row = await rowOf('products', product);
      expect(row['uuid'], isNull);
      expect(row['row_version'], isNull);
      expect((await rowOf('invoices', invoice))['series_no'], isNull);

      // Switched back whatever happens inside.
      await expectLater(
        sync.paused<void>(() async => throw StateError('x')),
        throwsStateError,
      );
      expect((await db.query('local_state')).single['paused'], 0);

      expect(await sync.fillMissing(), 2);
      row = await rowOf('products', product);
      expect(SyncSchema.isUuid(row['uuid']), isTrue);
      expect(row['row_version'], 1);
      expect(row['device_id'], '0');
      final filled = await rowOf('invoices', invoice);
      expect(SyncSchema.isUuid(filled['uuid']), isTrue);
      expect(filled['series_no'], 41);
      // Giving a row its identity is not a change of the row.
      expect(await sync.changeCount(), logBefore);
      expect(await sync.fillMissing(), 0);

      // And from here on it is a row like any other.
      await db.update('products', {'price_minor': 6},
          where: 'id = ?', whereArgs: [product]);
      expect((await rowOf('products', product))['row_version'], 2);
      expect(await sync.changeCount(), logBefore + 1);
    });

    test('a file without the device row is nobody\'s live database: its '
        'triggers do nothing', () async {
      await SyncRepository.detach(db);
      expect(await sync.identity(), isNull);
      final id = await insertProduct(db, name: 'In a file');
      expect((await rowOf('products', id))['uuid'], isNull);
      await db.delete('products', where: 'id = ?', whereArgs: [id]);
      expect(await db.query('change_log'), isEmpty);
      expect(await db.query('deleted_rows'), isEmpty);

      // Becoming a device (again) gives every row without one its uuid.
      final again = await insertProduct(db, name: 'Before');
      final identity = await sync.ensureIdentity();
      expect(SyncRepository.isInstallId(identity.deviceId), isTrue);
      expect(identity.deviceNo, 0);
      expect(identity.role, DeviceRole.standalone);
      final row = await rowOf('products', again);
      expect(SyncSchema.isUuid(row['uuid']), isTrue);
      expect(row['device_id'], '0');
      expect((await sync.ensureIdentity()).deviceId, identity.deviceId);
    });
  });

  group('keeping the change log small', () {
    Future<List<int>> seqs() async =>
        [for (final e in await sync.changes()) e.seq];

    test('one line per row: of several lines about a row the newest stays',
        () async {
      await sync.compact();
      final base = await seqs();
      final a = await insertProduct(db, name: 'A');
      final b = await insertProduct(db, name: 'B');
      for (var i = 0; i < 4; i++) {
        await db.update('products', {'price_minor': i},
            where: 'id = ?', whereArgs: [a]);
      }
      await db.delete('products', where: 'id = ?', whereArgs: [b]);
      // A: I U U U U; B: I D.
      expect(await sync.changeCount(), base.length + 7);
      final last = (await seqs()).last;

      expect(await sync.compact(), 5);
      final lines = (await sync.changes()).skip(base.length).toList();
      // (1.4.1) A's one line still says the row was MADE here: a device that
      // sends its work up must know a new row from a changed one.
      expect([for (final e in lines) e.op], ['I', 'D']);
      expect(lines.last.seq, last);
      expect(await sync.floor(), 0, reason: 'nothing a reader needs was lost');
      // The tombstone is young: it stays.
      expect(await db.query('deleted_rows'), hasLength(1));
      // Nothing to do the second time.
      expect(await sync.compact(), 0);
    });

    test('age: lines and tombstones older than the limit go, and the floor '
        'remembers how far', () async {
      final now = DateTime.now();
      final a = await insertProduct(db, name: 'A');
      await db.delete('products', where: 'id = ?', whereArgs: [a]);
      final old = await seqs();
      final ancient =
          now.subtract(const Duration(days: 91)).toUtc().millisecondsSinceEpoch;
      await db.update('change_log', {'at': ancient});
      await db.update('deleted_rows', {'deleted_at': ancient});
      final b = await insertProduct(db, name: 'B');
      final uuidB = SyncSchema.uuidText((await rowOf('products', b))['uuid']);

      await sync.compact(now: now);
      final left = await sync.changes();
      expect(left.single.rowUuid, uuidB);
      expect(await db.query('deleted_rows'), isEmpty);
      expect(await sync.floor(), old.last);

      // Not yet old enough: kept.
      await db.update('change_log',
          {'at': now.subtract(SyncRepository.keepFor - const Duration(days: 1)).toUtc().millisecondsSinceEpoch});
      expect(await sync.compact(now: now), 0);
      expect(await sync.changeCount(), 1);
      expect(await sync.floor(), old.last);
    });

    test('size: beyond the limit the oldest go; the floor never goes back, '
        'and the sequence never starts again', () async {
      for (var i = 0; i < 6; i++) {
        await insertProduct(db, name: 'P$i');
      }
      final all = await seqs();
      expect(await sync.compact(maxLines: 4), all.length - 4);
      expect(await seqs(), all.sublist(all.length - 4));
      final floor = await sync.floor();
      expect(floor, all[all.length - 5]);

      // Everything cut away: the floor is the last sequence ever cut…
      expect(await sync.compact(maxLines: 0), 4);
      expect(await sync.changeCount(), 0);
      expect(await sync.floor(), all.last);
      // …an empty log and a generous limit do not move it…
      expect(await sync.compact(), 0);
      expect(await sync.floor(), all.last);
      // …and the next change is numbered after everything that ever was.
      await insertProduct(db, name: 'Next');
      expect((await seqs()).single, greaterThan(all.last));
      expect(await sync.floor(), all.last);
    });

    test('the limits the app runs with', () {
      // Small in a shop of one device: the log is paid for in megabytes
      // and nobody reads it.
      expect(SyncRepository.keepFor, const Duration(days: 30));
      expect(SyncRepository.maxLines, 20000);
      // A Hub's log is what its clients read.
      expect(SyncRepository.hubKeepFor, const Duration(days: 90));
      expect(SyncRepository.hubMaxLines, 250000);
    });
  });
}
