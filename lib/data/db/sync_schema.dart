import 'dart:math';

import 'package:sqflite/sqflite.dart';

/// SYNC GROUNDWORK (app 1.3.0, schema version 13): what makes a row of this
/// database addressable from another device, and what records that it
/// changed. There is NO networking in this version — nothing leaves the
/// phone; these columns and tables are what version 1.4 will read.
///
/// EVERY SYNCHRONISABLE TABLE ([tables]) HAS
/// - `uuid`: the row's identity across devices (a random version-4 UUID,
///   UNIQUE). Inside one database everything still refers to rows by `id`.
/// - `device_id`: the device that wrote the row last.
/// - `row_version`: 1 when the row is made, +1 with every change.
/// - `created_at` / `updated_at`: epoch milliseconds, UTC. A table that
///   already had one of them keeps its own meaning (an invoice's
///   `created_at` is the date of the sale).
/// - `created_by_user_id` / `updated_by_user_id`: the user who was signed
///   in (`local_state.user_id`); NULL in a shop without users.
///
/// NOBODY WRITES THEM BY HAND. Three triggers per table do: after an insert
/// the row gets its uuid, device, version 1 and its author; after an update
/// the version goes up; after a delete a TOMBSTONE is left in `deleted_rows`
/// (the row's uuid, when, by which device, its last version + 1) — that is
/// the soft delete: the live tables are not kept full of dead rows (the
/// retention sweep and "archive a year" exist to free space, and a deleted
/// product's code and barcode must be free again), yet the deletion can
/// still be told to another device. All three add a line to `change_log`.
/// So a repository written tomorrow cannot forget any of it.
///
/// `local_state` (one row, id 1) is THIS DEVICE: its id, its name, its
/// number prefix, who is signed in, and `paused`. A database file WITHOUT
/// that row is not a device's live database — a backup's snapshot, an
/// archive file — and there the triggers do nothing at all (their WHEN
/// reads NULL). The same switch, `paused = 1`, is how a restore (and later
/// the sync itself) writes rows without logging them as changes made here.
abstract final class SyncSchema {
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

  /// The tables that belong to ONE device and never travel: the device's
  /// own state and counters, the lock-out counters of the users' PINs, the
  /// one-step undo records of the bulk price and cost changes, and the
  /// change log itself.
  static const List<String> localTables = [
    'local_state',
    'counters',
    'change_log',
    'deleted_rows',
    'user_pin_guards',
    'price_changes',
    'price_change_items',
    'cost_changes',
    'cost_change_items',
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

  /// Whether [text] is shaped like the UUIDs this app makes.
  static bool isUuid(String? text) =>
      text != null &&
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
              r'[0-9a-f]{12}$')
          .hasMatch(text);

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

  /// FOR A BULK LOAD INTO A NEW DATABASE (the demo's year of sales): drops
  /// the insert trigger of each of [tables] and returns what puts them back
  /// ([putInsertTriggersBack]) — the very text they were made with. SQLite
  /// compiles a table's triggers into every INSERT it prepares, whether
  /// they then fire or not, and that costs more than the insert itself.
  /// Only inside a transaction that also puts them back; the rows written
  /// meanwhile must carry their own uuid, or get one from [fill].
  static Future<List<String>> setInsertTriggersAside(
    Transaction txn,
    List<String> tables,
  ) async {
    final kept = <String>[];
    for (final table in tables) {
      final name = triggerName(table, 'ai');
      final rows = await txn.rawQuery(
        "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = ?",
        [name],
      );
      if (rows.isEmpty) continue;
      kept.add(rows.first['sql']! as String);
      await txn.execute('DROP TRIGGER "$name"');
    }
    return kept;
  }

  static Future<void> putInsertTriggersBack(
    Transaction txn,
    List<String> kept,
  ) async {
    for (final sql in kept) {
      await txn.execute(sql);
    }
  }

  /// On rows written while the triggers stood still: a document's number is
  /// its number in the series (what the insert trigger would have set).
  static Future<void> fillSeries(DatabaseExecutor db) async {
    await db.execute(
      'UPDATE invoices SET series_no = invoice_no WHERE series_no IS NULL',
    );
    await db.execute(
      'UPDATE invoice_returns SET series_no = return_no '
      'WHERE series_no IS NULL',
    );
    await db.execute(
      'UPDATE debt_transactions SET series_no = receipt_no '
      'WHERE series_no IS NULL AND receipt_no IS NOT NULL',
    );
  }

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
