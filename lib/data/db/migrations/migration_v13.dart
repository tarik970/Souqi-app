import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'migration.dart';

/// Schema version 13: USERS, PERMISSIONS, SHIFTS and the SYNC GROUNDWORK
/// (app version 1.3.0).
///
/// NOTHING THAT EXISTS CHANGES. Every existing row keeps every value it
/// had; it gains a `uuid`, the id of this device and version 1. Every new
/// table is empty except for the three preset roles and this device's own
/// row. A shop that never adds a second user and never opens a shift reads
/// none of it.
///
/// THIS DEVICE — `local_state` (one row, never in a backup)
/// - `device_id` (a UUID made here, once), `device_name` (editable),
///   `number_prefix` (the "Device prefix" setting: '' = numbers look as
///   they always did), `user_id` (who is signed in: what the triggers stamp
///   on every row), `paused` (1 = the sync triggers stand still).
///
/// SYNC COLUMNS, CHANGE LOG, TOMBSTONES — see `SyncSchema`
/// (lib/data/db/sync_schema.dart): every synchronisable table gets `uuid`,
/// `device_id`, `row_version`, `created_at`, `updated_at`,
/// `created_by_user_id`, `updated_by_user_id` and three triggers.
/// - `change_log`: sequence, table, uuid, operation (I / U / D), when,
///   device — one line per insert, update and delete, compacted by
///   `SyncRepository.compact`.
/// - `deleted_rows`: the tombstone of a deleted row (the soft delete).
///
/// USERS & PERMISSIONS
/// - `roles`: the presets OWNER / MANAGER / CASHIER (`preset_key`; `name`
///   NULL = the built-in name in the app's language) and the shop's own.
///   `permissions` is a JSON list of permission names
///   (lib/domain/models/permission.dart); the Owner role has every
///   permission whatever the list says. `discount_max_bp`: the largest
///   discount the role may give, in basis points of the subtotal.
/// - `users`: name, role, active flag, colour, initials, and a PIN of
///   their own as a salted hash (`pin_hash` / `pin_salt`, like the shop's).
///   THE FIRST USER IS THE PRIMARY OWNER (`is_primary` = 1): their PIN is
///   the shop's own PIN (the `pin_hash` setting, with its recovery code),
///   so the PIN the shop always had keeps working. The primary owner can
///   never be deactivated, removed or given another role, and no user row
///   is ever deleted (`removed_at` hides one) — the database itself refuses.
/// - `user_pin_guards`: wrong PIN attempts and the lock-out of each user,
///   on this device only.
///
/// WHO DID IT
/// - `invoices.cashier_name` (a snapshot, like the customer's name),
///   `voided_by_user_id`; `invoice_returns.cashier_name`;
///   `debt_transactions.cashier_name`; `price_changes` / `cost_changes
///   .created_by_user_id`. Everything else is the common
///   `created_by_user_id` / `updated_by_user_id`.
///
/// SHIFTS & THE CASH DRAWER
/// - `shifts`: who, on which device, from when to when; `owner_key` is the
///   user's id, or 0 in a shop without users — ONE OPEN SHIFT PER USER PER
///   DEVICE, by a unique index. At closing: who closed it, whether blind,
///   the note, `summary` (JSON: counts and totals for the report) and
///   `difference_base_minor` (all currencies' over/short, in base).
/// - `shift_cash`: one row per currency of a shift — the opening float,
///   and at closing the SNAPSHOT of what moved (cash sales, refunds, debt
///   payments, drawer expenses, cash in, cash out), what was expected, what
///   was counted (and the count by denomination, JSON), the difference, the
///   rate that day.
/// - `cash_movements`: cash in / cash out with a reason during a shift, and
///   ADJUSTMENT entries after it was closed (signed).
/// - A CLOSED SHIFT IS NEVER EDITED: triggers refuse any change to a closed
///   shift's rows, any delete, and any cash movement other than an
///   adjustment on a closed shift.
/// - `shift_id` on invoices, returns, ledger entries and expenses (and
///   `invoices.void_shift_id`): the open shift of whoever wrote the row,
///   stamped by the insert trigger.
///
/// NUMBERING
/// - `series_prefix` + `series_no` on invoices, returns and ledger entries
///   (receipts): the per-device series next to today's number. A ledger
///   entry that shows another document's number (the invoice of a sale on
///   credit, a return, the entry a reversal cancels) carries that
///   document's prefix and no `series_no`.
///   On one device `series_no` is the number itself; the prefix is the
///   device's `number_prefix` at that moment (NULL = none).
/// - `counters.block_end`: NULL = no limit. A counter that was handed a
///   block of numbers stops at its end (`CounterRepository.next`).
/// - `voucher_codes.reserved_device_id`: NULL = any device may sell the
///   code. A code reserved for another device is never taken here.
class MigrationV13 implements Migration {
  const MigrationV13();

  @override
  int get version => 13;

  /// The preset roles, in their order.
  static const String roleOwner = 'OWNER';
  static const String roleManager = 'MANAGER';
  static const String roleCashier = 'CASHIER';

  /// What a Manager may do when the shop first gets users: everything but
  /// deleting invoices, the cost and profit figures, the settings, backup
  /// and restore, and the users themselves.
  static const List<String> managerPermissions = [
    'sell',
    'discount',
    'changePrice',
    'sellBelowCost',
    'sellOnCredit',
    'debtPayments',
    'debtAdjust',
    'returns',
    'voidInvoices',
    'viewStatistics',
    'viewArchive',
    'manageProducts',
    'bulkPriceCost',
    'manageCustomers',
    'cardCodes',
    'expenses',
    'shifts',
    'cashInOut',
    'manageShifts',
  ];

  /// A Cashier: sells, takes debt payments, opens and closes their own
  /// shift. Everything else is off.
  static const List<String> cashierPermissions = [
    'sell',
    'debtPayments',
    'shifts',
  ];

  static const List<String> _tables = [
    '''
    CREATE TABLE local_state (
      id            INTEGER PRIMARY KEY CHECK (id = 1),
      device_id     TEXT NOT NULL,
      device_name   TEXT NOT NULL DEFAULT '',
      number_prefix TEXT NOT NULL DEFAULT '',
      user_id       INTEGER,
      paused        INTEGER NOT NULL DEFAULT 0 CHECK (paused IN (0,1)),
      created_at    INTEGER NOT NULL
    )''',
    '''
    CREATE TABLE change_log (
      seq        INTEGER PRIMARY KEY AUTOINCREMENT,
      table_name TEXT NOT NULL,
      row_uuid   TEXT NOT NULL,
      op         TEXT NOT NULL CHECK (op IN ('I','U','D')),
      at         INTEGER NOT NULL,
      device_id  TEXT
    )''',
    '''
    CREATE TABLE deleted_rows (
      table_name         TEXT NOT NULL,
      row_uuid           TEXT NOT NULL,
      row_version        INTEGER NOT NULL,
      deleted_at         INTEGER NOT NULL,
      device_id          TEXT,
      deleted_by_user_id INTEGER,
      PRIMARY KEY (table_name, row_uuid)
    )''',
    'CREATE INDEX idx_deleted_rows_at ON deleted_rows(deleted_at)',
    '''
    CREATE TABLE roles (
      id              INTEGER PRIMARY KEY AUTOINCREMENT,
      preset_key      TEXT UNIQUE,
      name            TEXT,
      permissions     TEXT NOT NULL DEFAULT '[]',
      discount_max_bp INTEGER NOT NULL DEFAULT 0
                      CHECK (discount_max_bp BETWEEN 0 AND 10000),
      is_active       INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
      sort_order      INTEGER NOT NULL DEFAULT 0,
      CHECK (preset_key IS NOT NULL OR name IS NOT NULL)
    )''',
    '''
    CREATE TABLE users (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      name       TEXT NOT NULL,
      role_id    INTEGER NOT NULL REFERENCES roles(id) ON DELETE RESTRICT,
      is_primary INTEGER NOT NULL DEFAULT 0 CHECK (is_primary IN (0,1)),
      pin_hash   TEXT,
      pin_salt   TEXT,
      is_active  INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
      removed_at INTEGER,
      color      INTEGER,
      initials   TEXT
    )''',
    'CREATE INDEX idx_users_role ON users(role_id)',
    // At most one primary owner.
    'CREATE UNIQUE INDEX idx_users_primary ON users(is_primary) '
        'WHERE is_primary = 1',
    '''
    CREATE TABLE user_pin_guards (
      user_id         INTEGER PRIMARY KEY,
      failed_attempts INTEGER NOT NULL DEFAULT 0,
      locked_until    INTEGER NOT NULL DEFAULT 0
    )''',
    '''
    CREATE TABLE shifts (
      id                    INTEGER PRIMARY KEY AUTOINCREMENT,
      shift_no              INTEGER NOT NULL,
      series_prefix         TEXT,
      user_id               INTEGER REFERENCES users(id) ON DELETE RESTRICT,
      owner_key             INTEGER NOT NULL DEFAULT 0,
      user_name             TEXT,
      opened_device_id      TEXT NOT NULL,
      opened_at             INTEGER NOT NULL,
      closed_at             INTEGER,
      closed_by_user_id     INTEGER,
      closed_by_name        TEXT,
      blind_close           INTEGER NOT NULL DEFAULT 0
                            CHECK (blind_close IN (0,1)),
      base_currency_code    TEXT NOT NULL,
      note                  TEXT,
      summary               TEXT,
      difference_base_minor INTEGER,
      CHECK (closed_at IS NULL OR closed_at >= opened_at)
    )''',
    // ONE OPEN SHIFT PER USER PER DEVICE.
    'CREATE UNIQUE INDEX idx_shifts_open '
        'ON shifts(owner_key, opened_device_id) WHERE closed_at IS NULL',
    'CREATE INDEX idx_shifts_opened ON shifts(opened_at)',
    'CREATE INDEX idx_shifts_user ON shifts(user_id)',
    '''
    CREATE TABLE shift_cash (
      id                    INTEGER PRIMARY KEY AUTOINCREMENT,
      shift_id              INTEGER NOT NULL
                            REFERENCES shifts(id) ON DELETE RESTRICT,
      currency_code         TEXT NOT NULL,
      opening_minor         INTEGER NOT NULL DEFAULT 0
                            CHECK (opening_minor >= 0),
      sales_minor           INTEGER,
      refunds_minor         INTEGER,
      payments_minor        INTEGER,
      expenses_minor        INTEGER,
      cash_in_minor         INTEGER,
      cash_out_minor        INTEGER,
      expected_minor        INTEGER,
      counted_minor         INTEGER CHECK (counted_minor IS NULL
                                           OR counted_minor >= 0),
      difference_minor      INTEGER,
      denominations         TEXT,
      rate_num              INTEGER CHECK (rate_num IS NULL OR rate_num > 0),
      rate_den              INTEGER CHECK (rate_den IS NULL OR rate_den > 0),
      difference_base_minor INTEGER,
      UNIQUE (shift_id, currency_code)
    )''',
    '''
    CREATE TABLE cash_movements (
      id                  INTEGER PRIMARY KEY AUTOINCREMENT,
      shift_id            INTEGER NOT NULL
                          REFERENCES shifts(id) ON DELETE RESTRICT,
      kind                TEXT NOT NULL
                          CHECK (kind IN ('IN','OUT','ADJUSTMENT')),
      amount_minor        INTEGER NOT NULL CHECK (amount_minor != 0),
      currency_code       TEXT NOT NULL,
      reason              TEXT NOT NULL,
      user_name           TEXT,
      approved_by_user_id INTEGER,
      created_at          INTEGER NOT NULL,
      CHECK (kind = 'ADJUSTMENT' OR amount_minor > 0)
    )''',
    'CREATE INDEX idx_cash_movements_shift ON cash_movements(shift_id)',
  ];

  static const List<String> _columns = [
    // Who did it.
    'ALTER TABLE invoices ADD COLUMN cashier_name TEXT',
    'ALTER TABLE invoices ADD COLUMN voided_by_user_id INTEGER',
    'ALTER TABLE invoice_returns ADD COLUMN cashier_name TEXT',
    'ALTER TABLE debt_transactions ADD COLUMN cashier_name TEXT',
    'ALTER TABLE price_changes ADD COLUMN created_by_user_id INTEGER',
    'ALTER TABLE cost_changes ADD COLUMN created_by_user_id INTEGER',
    // The shift a row that moves cash belongs to.
    'ALTER TABLE invoices ADD COLUMN shift_id INTEGER',
    'ALTER TABLE invoices ADD COLUMN void_shift_id INTEGER',
    'ALTER TABLE invoice_returns ADD COLUMN shift_id INTEGER',
    'ALTER TABLE debt_transactions ADD COLUMN shift_id INTEGER',
    'ALTER TABLE expenses ADD COLUMN shift_id INTEGER',
    // The per-device number series.
    'ALTER TABLE invoices ADD COLUMN series_prefix TEXT',
    'ALTER TABLE invoices ADD COLUMN series_no INTEGER',
    'ALTER TABLE invoice_returns ADD COLUMN series_prefix TEXT',
    'ALTER TABLE invoice_returns ADD COLUMN series_no INTEGER',
    'ALTER TABLE debt_transactions ADD COLUMN series_prefix TEXT',
    'ALTER TABLE debt_transactions ADD COLUMN series_no INTEGER',
    // Ready for per-device blocks.
    'ALTER TABLE counters ADD COLUMN block_end INTEGER',
    'ALTER TABLE voucher_codes ADD COLUMN reserved_device_id TEXT',
  ];

  /// On every row that exists: its number is its number in the series.
  static const List<String> _seriesOfOldRows = [
    'UPDATE invoices SET series_no = invoice_no',
    'UPDATE invoice_returns SET series_no = return_no',
    'UPDATE debt_transactions SET series_no = receipt_no '
        'WHERE receipt_no IS NOT NULL',
  ];

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';
  static const String _user = '(SELECT user_id FROM local_state WHERE id = 1)';

  static String _same(List<String> columns) =>
      columns.map((c) => 'NEW.$c IS OLD.$c').join(' AND ');

  static const List<String> _shiftFrozen = [
    'id',
    'shift_no',
    'series_prefix',
    'user_id',
    'owner_key',
    'user_name',
    'opened_device_id',
    'opened_at',
    'closed_at',
    'closed_by_user_id',
    'closed_by_name',
    'blind_close',
    'base_currency_code',
    'note',
    'summary',
    'difference_base_minor',
  ];

  static const List<String> _shiftCashFrozen = [
    'id',
    'shift_id',
    'currency_code',
    'opening_minor',
    'sales_minor',
    'refunds_minor',
    'payments_minor',
    'expenses_minor',
    'cash_in_minor',
    'cash_out_minor',
    'expected_minor',
    'counted_minor',
    'difference_minor',
    'denominations',
    'rate_num',
    'rate_den',
    'difference_base_minor',
  ];

  static const List<String> _movementFrozen = [
    'id',
    'shift_id',
    'kind',
    'amount_minor',
    'currency_code',
    'reason',
    'user_name',
    'approved_by_user_id',
    'created_at',
  ];

  static final List<String> _guards = [
    // ---- Who voided an invoice, and in which shift -----------------------
    '''
    CREATE TRIGGER trg_invoice_void_stamp AFTER UPDATE OF voided_at ON invoices
    WHEN $_live AND OLD.voided_at IS NULL AND NEW.voided_at IS NOT NULL
    BEGIN
      UPDATE invoices SET
        voided_by_user_id = COALESCE(NEW.voided_by_user_id, $_user),
        void_shift_id = COALESCE(NEW.void_shift_id, ${_Sync13.openShiftSql})
      WHERE id = NEW.id;
    END''',
    // ---- The undo records of the bulk changes ----------------------------
    '''
    CREATE TRIGGER trg_price_changes_author AFTER INSERT ON price_changes
    WHEN $_live AND NEW.created_by_user_id IS NULL
    BEGIN
      UPDATE price_changes SET created_by_user_id = $_user WHERE id = NEW.id;
    END''',
    '''
    CREATE TRIGGER trg_cost_changes_author AFTER INSERT ON cost_changes
    WHEN $_live AND NEW.created_by_user_id IS NULL
    BEGIN
      UPDATE cost_changes SET created_by_user_id = $_user WHERE id = NEW.id;
    END''',
    // ---- The ledger: a row's identity and author are set once ------------
    '''
    CREATE TRIGGER trg_debt_identity_frozen
    BEFORE UPDATE ON debt_transactions
    WHEN (OLD.uuid IS NOT NULL AND NEW.uuid IS NOT OLD.uuid)
      OR (OLD.created_by_user_id IS NOT NULL
          AND NEW.created_by_user_id IS NOT OLD.created_by_user_id)
      OR (OLD.shift_id IS NOT NULL AND NEW.shift_id IS NOT OLD.shift_id)
      OR (OLD.series_no IS NOT NULL AND NEW.series_no IS NOT OLD.series_no)
    BEGIN
      SELECT RAISE(ABORT, 'ledger entries are never edited');
    END''',
    // ---- Users -------------------------------------------------------------
    '''
    CREATE TRIGGER trg_users_no_delete BEFORE DELETE ON users
    BEGIN
      SELECT RAISE(ABORT, 'users are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_users_primary_guard BEFORE UPDATE ON users
    WHEN OLD.is_primary = 1 AND (
      NEW.is_primary IS NOT 1 OR NEW.is_active IS NOT 1
      OR NEW.removed_at IS NOT NULL
      OR NEW.role_id IS NOT (SELECT id FROM roles WHERE preset_key = 'OWNER'))
    BEGIN
      SELECT RAISE(ABORT, 'the owner cannot be removed or demoted');
    END''',
    '''
    CREATE TRIGGER trg_users_primary_insert BEFORE INSERT ON users
    WHEN NEW.is_primary = 1 AND (
      NEW.is_active IS NOT 1 OR NEW.removed_at IS NOT NULL
      OR NEW.role_id IS NOT (SELECT id FROM roles WHERE preset_key = 'OWNER'))
    BEGIN
      SELECT RAISE(ABORT, 'the first user is the owner');
    END''',
    '''
    CREATE TRIGGER trg_roles_preset_delete BEFORE DELETE ON roles
    WHEN OLD.preset_key IS NOT NULL
    BEGIN
      SELECT RAISE(ABORT, 'a preset role is never deleted');
    END''',
    '''
    CREATE TRIGGER trg_roles_preset_frozen BEFORE UPDATE ON roles
    WHEN NEW.preset_key IS NOT OLD.preset_key
      OR (OLD.preset_key = 'OWNER' AND NEW.is_active IS NOT 1)
    BEGIN
      SELECT RAISE(ABORT, 'a preset role stays what it is');
    END''',
    // ---- Shifts: a closed shift is never edited --------------------------
    '''
    CREATE TRIGGER trg_shift_no_delete BEFORE DELETE ON shifts
    BEGIN
      SELECT RAISE(ABORT, 'shifts are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_shift_closed_frozen BEFORE UPDATE ON shifts
    WHEN OLD.closed_at IS NOT NULL AND NOT (${_same(_shiftFrozen)})
    BEGIN
      SELECT RAISE(ABORT, 'a closed shift is never edited');
    END''',
    '''
    CREATE TRIGGER trg_shift_cash_no_delete BEFORE DELETE ON shift_cash
    BEGIN
      SELECT RAISE(ABORT, 'shift cash rows are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_shift_cash_insert BEFORE INSERT ON shift_cash
    WHEN $_live
      AND (SELECT closed_at FROM shifts WHERE id = NEW.shift_id) IS NOT NULL
    BEGIN
      SELECT RAISE(ABORT, 'a closed shift is never edited');
    END''',
    '''
    CREATE TRIGGER trg_shift_cash_frozen BEFORE UPDATE ON shift_cash
    WHEN (SELECT closed_at FROM shifts WHERE id = OLD.shift_id) IS NOT NULL
      AND NOT (${_same(_shiftCashFrozen)})
    BEGIN
      SELECT RAISE(ABORT, 'a closed shift is never edited');
    END''',
    '''
    CREATE TRIGGER trg_cash_movement_no_delete BEFORE DELETE ON cash_movements
    BEGIN
      SELECT RAISE(ABORT, 'cash movements are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_cash_movement_frozen BEFORE UPDATE ON cash_movements
    WHEN NOT (${_same(_movementFrozen)})
      AND NOT (OLD.user_name IS NULL AND ${_same(_movementFrozen.where((c) => c != 'user_name').toList())})
    BEGIN
      SELECT RAISE(ABORT, 'cash movements are never edited');
    END''',
    // Cash goes in and out of an OPEN shift; a closed one only takes
    // adjustments. (Like the insert guard of shift_cash: only on a device's
    // live database — a snapshot, a restore and later the sync copy the
    // rows of closed shifts as they are.)
    '''
    CREATE TRIGGER trg_cash_movement_insert BEFORE INSERT ON cash_movements
    WHEN $_live AND (
      (NEW.kind != 'ADJUSTMENT'
          AND (SELECT closed_at FROM shifts WHERE id = NEW.shift_id)
              IS NOT NULL)
      OR (NEW.kind = 'ADJUSTMENT'
          AND (SELECT closed_at FROM shifts WHERE id = NEW.shift_id) IS NULL))
    BEGIN
      SELECT RAISE(ABORT, 'wrong kind of cash movement for this shift');
    END''',
  ];

  static const List<String> _indexes = [
    'CREATE INDEX idx_invoices_shift ON invoices(shift_id) '
        'WHERE shift_id IS NOT NULL',
    'CREATE INDEX idx_invoices_void_shift ON invoices(void_shift_id) '
        'WHERE void_shift_id IS NOT NULL',
    'CREATE INDEX idx_returns_shift ON invoice_returns(shift_id) '
        'WHERE shift_id IS NOT NULL',
    'CREATE INDEX idx_debt_shift ON debt_transactions(shift_id) '
        'WHERE shift_id IS NOT NULL',
    'CREATE INDEX idx_expenses_shift ON expenses(shift_id) '
        'WHERE shift_id IS NOT NULL',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final statement in _tables) {
      await db.execute(statement);
    }
    for (final statement in _columns) {
      await db.execute(statement);
    }
    for (final statement in _seriesOfOldRows) {
      await db.execute(statement);
    }

    // This device. Made BEFORE the triggers exist and before any row is
    // stamped: every row the database already holds becomes a row of this
    // device, version 1.
    final deviceId = _Sync13.newUuid();
    await db.insert('local_state', {
      'id': 1,
      'device_id': deviceId,
      'created_at': now,
    });
    for (final table in _Sync13.tables) {
      await _Sync13.install(db, table, deviceId: deviceId, at: now);
    }
    for (final statement in _guards) {
      await db.execute(statement);
    }
    for (final statement in _indexes) {
      await db.execute(statement);
    }

    // The preset roles — inserted with the triggers in place, like every
    // row from now on.
    const presets = [
      (roleOwner, <String>[], 10000),
      (roleManager, managerPermissions, 10000),
      (roleCashier, cashierPermissions, 0),
    ];
    for (var i = 0; i < presets.length; i++) {
      await db.insert('roles', {
        'preset_key': presets[i].$1,
        'permissions': jsonEncode(presets[i].$2),
        'discount_max_bp': presets[i].$3,
        'sort_order': i,
      });
    }
  }
}

/// THE SYNC GROUNDWORK AS VERSION 13 MADE IT — a copy of what
/// `SyncSchema` was in app 1.3.0, kept here so that this step goes on
/// producing exactly the version-13 database whatever `SyncSchema` has
/// become since (version 14 changed the shape of the ids, of the change log
/// and of every trigger; it starts from what this leaves).
abstract final class _Sync13 {
  /// The tables whose rows travel between devices, parents first.
  static const List<String> tables = [
    'settings',
    'currencies',
    'units',
    'products',
    'product_packages',
    'price_levels',
    'product_level_prices',
    'package_level_prices',
    'customers',
    'customer_accounts',
    'customer_prices',
    'roles',
    'users',
    'shifts',
    'shift_cash',
    'cash_movements',
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
    'voucher_batches',
    'voucher_codes',
    'debt_transactions',
    'expense_categories',
    'recurring_expenses',
    'expenses',
    'archive_runs',
    'archived_days',
    'audit_log',
  ];

  /// The columns every table of [tables] has (added when missing).
  static const Map<String, String> columns = {
    'uuid': 'TEXT',
    'device_id': 'TEXT',
    'row_version': 'INTEGER',
    'created_at': 'INTEGER',
    'updated_at': 'INTEGER',
    'created_by_user_id': 'INTEGER',
    'updated_by_user_id': 'INTEGER',
  };

  /// A random version-4 UUID, in SQL (sqlite 3.9: no extension needed).
  static const String uuidSql = "(lower(hex(randomblob(4))) || '-' || "
      "lower(hex(randomblob(2))) || '-4' || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      "substr('89ab', 1 + (random() & 3), 1) || "
      "substr(lower(hex(randomblob(2))), 2) || '-' || "
      'lower(hex(randomblob(6))))';

  /// Now, epoch milliseconds UTC, in SQL.
  static const String nowSql =
      "CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)";

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';
  static const String _device =
      '(SELECT device_id FROM local_state WHERE id = 1)';
  static const String _user = '(SELECT user_id FROM local_state WHERE id = 1)';

  /// The open shift of whoever is signed in on this device (NULL = none):
  /// what "attached to the open shift" means for every row that moves cash.
  static const String openShiftSql = '(SELECT s.id FROM shifts s '
      'WHERE s.closed_at IS NULL '
      'AND s.owner_key = COALESCE($_user, 0) '
      'AND s.opened_device_id = $_device LIMIT 1)';

  static const String _userName = '(SELECT u.name FROM users u '
      'WHERE u.id = $_user)';
  static const String _prefix =
      "NULLIF((SELECT number_prefix FROM local_state WHERE id = 1), '')";

  /// What the insert trigger of a table sets beside the common columns —
  /// each only when the insert itself left it NULL.
  static const Map<String, Map<String, String>> insertStamps = {
    'invoices': {
      'cashier_name': _userName,
      'shift_id': openShiftSql,
      'series_prefix': _prefix,
      'series_no': 'NEW.invoice_no',
    },
    'invoice_returns': {
      'cashier_name': _userName,
      'shift_id': openShiftSql,
      'series_prefix': _prefix,
      'series_no': 'NEW.return_no',
    },
    'debt_transactions': {
      'cashier_name': _userName,
      'shift_id': openShiftSql,
      // The prefix goes with the document number the entry SHOWS: its own
      // receipt number (a payment), the invoice's (a sale on credit), the
      // return's — each given in this same transaction, on this device. The
      // account keeps saying "B-123" after the invoice itself is deleted.
      // A REVERSAL shows the number of the entry it cancels and so takes
      // THAT entry's prefix, whatever this device's prefix is today. An
      // entry without a document number has none.
      'series_prefix': 'CASE WHEN NEW.reverses_id IS NOT NULL THEN '
          '(SELECT o.series_prefix FROM debt_transactions o '
          'WHERE o.id = NEW.reverses_id) '
          'WHEN NEW.receipt_no IS NULL '
          'AND NEW.invoice_no IS NULL AND NEW.return_no IS NULL '
          'THEN NULL ELSE $_prefix END',
      'series_no': 'NEW.receipt_no',
    },
    'expenses': {'shift_id': openShiftSql},
    'cash_movements': {'user_name': _userName},
  };

  /// A new random version-4 UUID, made in Dart.
  static String newUuid([Random? random]) {
    final source = random ?? Random.secure();
    final b = List<int>.generate(16, (_) => source.nextInt(256));
    b[6] = (b[6] & 0x0F) | 0x40;
    b[8] = (b[8] & 0x3F) | 0x80;
    String hex(int from, int to) => [
          for (var i = from; i < to; i++) b[i].toRadixString(16).padLeft(2, '0'),
        ].join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-'
        '${hex(10, 16)}';
  }

  static Future<Set<String>> _columnsOf(
    DatabaseExecutor db,
    String table,
  ) async =>
      {
        for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
          row['name'] as String,
      };

  /// Adds the columns of [columns] that [table] does not have yet.
  static Future<void> addColumns(DatabaseExecutor db, String table) async {
    final existing = await _columnsOf(db, table);
    for (final MapEntry(key: name, value: type) in columns.entries) {
      if (existing.contains(name)) continue;
      await db.execute('ALTER TABLE "$table" ADD COLUMN $name $type');
    }
  }

  /// Gives every row of [table] that has no uuid one, with version 1 and
  /// [deviceId] — the rows from before version 13, and rows written while
  /// the triggers were paused. Nothing else of a row changes: a missing
  /// `created_at` / `updated_at` becomes [at], an existing one stays.
  static Future<int> fill(
    DatabaseExecutor db,
    String table, {
    required String? deviceId,
    required int at,
  }) =>
      db.rawUpdate(
        'UPDATE "$table" SET uuid = $uuidSql, '
        'device_id = COALESCE(device_id, ?), '
        'row_version = COALESCE(row_version, 1), '
        'created_at = COALESCE(created_at, ?), '
        'updated_at = COALESCE(updated_at, ?) '
        'WHERE uuid IS NULL',
        [deviceId, at, at],
      );

  /// THE ROWS THAT GO WITH THEIR PARENT (`ON DELETE CASCADE`, and a
  /// package's special prices): table → the conditions that say "every
  /// parent of the row is still there". A row that goes because its parent
  /// went leaves NO tombstone and no line in the change log — the parent's
  /// tombstone says it all, another device's own cascade does the same, and
  /// deleting ten thousand old invoices does not write fifty thousand
  /// tombstones for their lines. (SQLite runs the cascade after the parent
  /// row is gone, so the child's trigger sees that it is.) A line removed
  /// on its own — its parent stays — is recorded like any other row.
  static const Map<String, List<String>> cascadeParents = {
    'invoice_items': ['EXISTS (SELECT 1 FROM invoices p WHERE p.id = OLD.invoice_id)'],
    'invoice_returns': ['EXISTS (SELECT 1 FROM invoices p WHERE p.id = OLD.invoice_id)'],
    'invoice_return_items': [
      'EXISTS (SELECT 1 FROM invoice_returns p WHERE p.id = OLD.return_id)',
      'EXISTS (SELECT 1 FROM invoice_items p WHERE p.id = OLD.invoice_item_id)',
    ],
    'product_level_prices': [
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
      'EXISTS (SELECT 1 FROM price_levels p WHERE p.id = OLD.level_id)',
    ],
    'product_packages': ['EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)'],
    'package_level_prices': [
      'EXISTS (SELECT 1 FROM product_packages p WHERE p.id = OLD.package_id)',
      'EXISTS (SELECT 1 FROM price_levels p WHERE p.id = OLD.level_id)',
    ],
    'customer_prices': [
      'EXISTS (SELECT 1 FROM customers p WHERE p.id = OLD.customer_id)',
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
      '(OLD.package_id = 0 OR EXISTS '
          '(SELECT 1 FROM product_packages p WHERE p.id = OLD.package_id))',
    ],
    'archived_days': ['EXISTS (SELECT 1 FROM archive_runs p WHERE p.id = OLD.archive_id)'],
  };

  /// The unique index on a table's uuid.
  static String uuidIndex(String table) =>
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_${table}_uuid ON "$table"(uuid)';

  static String triggerName(String table, String event) =>
      'trg_sync_${table}_$event';

  /// The three triggers of [table]: after insert, after update, after
  /// delete.
  static List<String> triggers(String table) {
    final stamps = insertStamps[table] ?? const <String, String>{};
    final extra = [
      for (final MapEntry(key: column, value: sql) in stamps.entries)
        '$column = COALESCE(NEW.$column, $sql)',
    ];
    final parents = [
      for (final condition in cascadeParents[table] ?? const <String>[])
        ' AND $condition',
    ].join();
    return [
      // A row inserted WITH a uuid (a restore's fix-up, later the sync)
      // keeps it; everything is only filled where the insert left NULL.
      '''
      CREATE TRIGGER ${triggerName(table, 'ai')} AFTER INSERT ON "$table"
      WHEN $_live
      BEGIN
        UPDATE "$table" SET
          uuid = COALESCE(NEW.uuid, $uuidSql),
          device_id = COALESCE(NEW.device_id, $_device),
          row_version = COALESCE(NEW.row_version, 1),
          created_at = COALESCE(NEW.created_at, $nowSql),
          updated_at = COALESCE(NEW.updated_at, $nowSql),
          created_by_user_id = COALESCE(NEW.created_by_user_id, $_user)${extra.isEmpty ? '' : ',\n          ${extra.join(',\n          ')}'}
        WHERE rowid = NEW.rowid;
        INSERT INTO change_log (table_name, row_uuid, op, at, device_id)
          SELECT '$table', t.uuid, 'I', $nowSql, $_device
          FROM "$table" t WHERE t.rowid = NEW.rowid;
      END''',
      // Not for the insert trigger's own update (the row had no version
      // yet), and not for this trigger's own (it changes the version).
      // `updated_at` moves unless the statement set it itself.
      '''
      CREATE TRIGGER ${triggerName(table, 'au')} AFTER UPDATE ON "$table"
      WHEN $_live
        AND OLD.row_version IS NOT NULL
        AND NEW.row_version IS OLD.row_version
      BEGIN
        UPDATE "$table" SET
          row_version = OLD.row_version + 1,
          updated_at = CASE WHEN NEW.updated_at IS OLD.updated_at
            THEN $nowSql ELSE NEW.updated_at END,
          device_id = $_device,
          updated_by_user_id = $_user
        WHERE rowid = NEW.rowid;
        INSERT INTO change_log (table_name, row_uuid, op, at, device_id)
          VALUES ('$table', NEW.uuid, 'U', $nowSql, $_device);
      END''',
      '''
      CREATE TRIGGER ${triggerName(table, 'ad')} AFTER DELETE ON "$table"
      WHEN $_live AND OLD.uuid IS NOT NULL$parents
      BEGIN
        INSERT OR REPLACE INTO deleted_rows
          (table_name, row_uuid, row_version, deleted_at, device_id,
           deleted_by_user_id)
          VALUES ('$table', OLD.uuid, COALESCE(OLD.row_version, 0) + 1,
                  $nowSql, $_device, $_user);
        INSERT INTO change_log (table_name, row_uuid, op, at, device_id)
          VALUES ('$table', OLD.uuid, 'D', $nowSql, $_device);
      END''',
    ];
  }

  /// Everything [table] needs to be a synchronisable table: the columns,
  /// a uuid for the rows it already holds, the unique index, the triggers.
  static Future<void> install(
    DatabaseExecutor db,
    String table, {
    required String? deviceId,
    required int at,
  }) async {
    await addColumns(db, table);
    await fill(db, table, deviceId: deviceId, at: at);
    await db.execute(uuidIndex(table));
    for (final trigger in triggers(table)) {
      await db.execute(trigger);
    }
  }
}
