import 'package:sqflite/sqflite.dart';

import '../soft_link_repair.dart';
import '../sync_schema.dart';
import 'migration.dart';

/// Schema version 14: THE SHAPE THE MULTI-DEVICE SYNC READS (app version
/// 1.4.0). Version 13 laid the groundwork; this step changes what must be
/// final BEFORE two devices ever exchange a row — after the first pairing
/// an id can never be changed again. docs/sync-design.md says why each
/// choice was made (§14 has the measurements).
///
/// NOTHING A SHOP SEES CHANGES, AND NO ROW IS LOST. A shop that never pairs
/// a second device runs exactly as it did: it is device 0 of a shop of one.
///
/// ROW IDS — every table of `SyncSchema.tables`
/// - `uuid` becomes 16 BYTES, time-ordered (6 bytes of time from the row's
///   `created_at`, 10 random bytes) instead of 36 characters. No other
///   device has ever seen a version-13 id (there was no networking), so the
///   ids are simply made anew, in SQL; no row passes through Dart.
/// - `device_id` becomes the device NUMBER, as text: '0' on every row.
/// - The columns keep their names and declared type (SQLite 3.9 cannot
///   retype a column, and a BLOB in a TEXT column is stored as a BLOB).
/// Measured at 50,000 sales: 28 MB of 78 MB saved.
///
/// THE CHANGE LOG AND THE TOMBSTONES — recreated, compact, EMPTY (nobody
/// had read them): `change_log(seq, tbl, row_uuid, op, at, device_no,
/// cols)` with the table and the operation as small numbers
/// (`SyncSchema.tableNo`) and `cols`, the mask of the columns an update
/// changed; `deleted_rows(tbl, row_uuid, row_version, deleted_at,
/// device_no, deleted_by_user_id, natural_key)`, WITHOUT ROWID.
///
/// THE TRIGGERS — all made again (`SyncSchema.triggers`): the new id, shop
/// time, the column mask, "a link cleared by its parent's delete is not a
/// change", settings that stay on the device, and the `ro_mask` guard.
///
/// THIS DEVICE — `local_state` gains
/// - `device_no` (0 = the first device of a shop), `role` (S standalone /
///   H hub / C client), `shop_id` (16 bytes, NULL until the shop has a Hub),
///   `epoch` (which Hub is the Hub), `clock_offset_ms` (shop time − this
///   device's clock; 0 unless a client), `ro_mask` (one bit per table: the
///   tables this device may not write in this version; 0 unless a client).
///
/// NEW TABLES
/// - `devices` (SYNCED): the devices of the shop — number, name, prefix,
///   whether it is the Hub, its public key, model, app and schema version,
///   when it was paired and when it was removed. Empty in a shop that never
///   pairs.
/// - `sync_state` (LOCAL, key → value): what this device knows about the
///   sync — its cursors, the Hub's key and address, when it last synced.
/// - `sync_peers` (LOCAL, on the Hub): one row per client — its key, how
///   far it has pulled, when it was last seen.
/// - `local_setting_keys` (LOCAL): the keys of the settings that never
///   leave a device (`SettingsKeys.localKeys`; refreshed at every start).
///
/// NUMBERS — a stored document number is `device number × 10⁹ + the number
/// in the device's own series`. Device 0 keeps exactly the numbers it has.
/// `series_no` is the series part (already equal to the number everywhere);
/// `idx_invoices_series` is for "find invoice 123 of any device".
///
/// CARD CODES — `trg_voucher_sold_owner`: in a shop with several devices a
/// code is only ever marked SOLD by the device it is reserved to.
///
/// LINKS WITHOUT `REFERENCES` INTO TABLES WHOSE IDS COME BACK
/// (`SyncSchema.softLinks`: an audit line's product and subject, the
/// customer a card code was sold to) — those that point at no row are
/// cleared; `trg_soft_links_*` clear them from now on when the row goes,
/// and three partial indexes find them. Before, such a link silently
/// pointed at whatever product or customer got the old id next.
///
/// …AND THOSE THAT ALREADY POINT AT THE WRONG ROW (added with app 1.4.1): a
/// link whose row was deleted and whose id a LATER row took is cleared too
/// — a link stays only when it is proven right (`SoftLinkRepair`: the row
/// is there, and it was there when the link was written). What was cleared
/// is counted in ONE line of the audit log (`LINK_REPAIR`). A database
/// that app 1.4.0 had already brought to 14 gets the same repair once,
/// after it is opened (`Schema14Followup.repairLinksOnce`).
///
/// THE FILE IS NOT SMALLER YET. The rows shrank where they lie and the old
/// change log is on the free list; only a VACUUM gives the storage back,
/// and a VACUUM cannot run in a migration's transaction. The step leaves a
/// flag ([vacuumCounter] = [vacuumDue], in the local `counters`) on a
/// database that holds a shop, and the app rewrites the file ONCE after it
/// is open — when the phone has free storage of at least twice the
/// database (`Schema14Followup.vacuumOnce`).
class MigrationV14 implements Migration {
  const MigrationV14();

  @override
  int get version => 14;

  /// "This file is worth a VACUUM once it is open" — a row of the local
  /// table `counters` (not synced; a backup carries it).
  static const String vacuumCounter = 'schema14_vacuum';
  static const int vacuumDue = 1;

  /// The synchronisable tables that exist when this step starts (version
  /// 13's), parents first. A copy on purpose: `SyncSchema.tables` grows
  /// with later versions.
  static const List<String> _tables13 = [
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

  /// The settings that stay on a device, as app 1.4.0 knew them (what
  /// `SettingsKeys.localKeys` was). The app refreshes the table from the
  /// live list at every start, so a later version's new key needs no step.
  static const List<String> localSettingKeys = [
    'app_language',
    'auto_delete_last_run_at',
    'backup_auto_enabled',
    'backup_auto_enabled_at',
    'backup_auto_keep_days',
    'backup_last_at',
    'base_font_size',
    'cut_paper',
    'daily_summary_enabled',
    'daily_summary_enabled_at',
    'debt_report_enabled',
    'debt_report_enabled_at',
    'debt_report_folder_kind',
    'debt_report_folder_name',
    'debt_report_folder_uri',
    'debt_report_formats',
    'debt_report_keep_days',
    'debt_report_minute',
    'debt_report_notify',
    'doc_format_invoice',
    'doc_format_receipt',
    'doc_format_return',
    'doc_format_statement',
    'escpos_image_mode',
    'fatura_warning_shown',
    'feed_lines',
    'keep_printer_connected',
    'last_new_item_unit_id',
    'license_code',
    'license_state',
    'output_mode',
    'paper_width_mm',
    'pin_failed_attempts',
    'pin_locked_until',
    'pin_recovery_failed_attempts',
    'pin_recovery_locked_until',
    'pin_recovery_offer_shown',
    'price_check_enabled',
    'print_chunk_delay_ms',
    'print_chunk_size',
    'printable_dots_override',
    'printer_dpi',
    'printer_languages',
    'printer_mac',
    'printer_name',
    'printer_offsets',
    'setup_done',
    'share_width_mm',
    'show_cash_received',
    'side_margin_mm',
    'tspl_one_is_black',
  ];

  static const List<String> _localState = [
    'ALTER TABLE local_state ADD COLUMN device_no INTEGER NOT NULL DEFAULT 0',
    "ALTER TABLE local_state ADD COLUMN role TEXT NOT NULL DEFAULT 'S'",
    'ALTER TABLE local_state ADD COLUMN shop_id BLOB',
    'ALTER TABLE local_state ADD COLUMN epoch INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE local_state ADD COLUMN clock_offset_ms INTEGER NOT NULL '
        'DEFAULT 0',
    'ALTER TABLE local_state ADD COLUMN ro_mask INTEGER NOT NULL DEFAULT 0',
  ];

  static const List<String> _newTables = [
    '''
    CREATE TABLE change_log (
      seq       INTEGER PRIMARY KEY AUTOINCREMENT,
      tbl       INTEGER NOT NULL,
      row_uuid  BLOB NOT NULL,
      op        INTEGER NOT NULL CHECK (op IN (1,2,3)),
      at        INTEGER NOT NULL,
      device_no INTEGER,
      cols      INTEGER
    )''',
    // "Is this the row's newest line?" — asked for every line the Hub
    // hands to a client (a row travels once, at its last change), and by
    // the folding of one row's lines into one.
    'CREATE INDEX idx_change_log_row ON change_log(tbl, row_uuid, seq)',
    '''
    CREATE TABLE deleted_rows (
      tbl                INTEGER NOT NULL,
      row_uuid           BLOB NOT NULL,
      row_version        INTEGER NOT NULL,
      deleted_at         INTEGER NOT NULL,
      device_no          INTEGER,
      deleted_by_user_id INTEGER,
      natural_key        TEXT,
      PRIMARY KEY (tbl, row_uuid)
    ) WITHOUT ROWID''',
    'CREATE INDEX idx_deleted_rows_at ON deleted_rows(deleted_at)',
    '''
    CREATE TABLE devices (
      id             INTEGER PRIMARY KEY AUTOINCREMENT,
      device_no      INTEGER NOT NULL UNIQUE,
      install_id     TEXT NOT NULL,
      name           TEXT NOT NULL DEFAULT '',
      prefix         TEXT NOT NULL DEFAULT '',
      is_hub         INTEGER NOT NULL DEFAULT 0 CHECK (is_hub IN (0,1)),
      public_key     BLOB,
      model          TEXT,
      app_version    TEXT,
      schema_version INTEGER,
      license_id     INTEGER,
      paired_at      INTEGER NOT NULL,
      revoked_at     INTEGER,
      uuid               TEXT,
      device_id          TEXT,
      row_version        INTEGER,
      created_at         INTEGER,
      updated_at         INTEGER,
      created_by_user_id INTEGER,
      updated_by_user_id INTEGER
    )''',
    '''
    CREATE TABLE sync_state (
      key   TEXT PRIMARY KEY,
      value
    ) WITHOUT ROWID''',
    '''
    CREATE TABLE sync_peers (
      device_no      INTEGER PRIMARY KEY,
      public_key     BLOB NOT NULL,
      pulled_seq     INTEGER NOT NULL DEFAULT 0,
      pushed_seq     INTEGER NOT NULL DEFAULT 0,
      last_seen_at   INTEGER,
      last_address   TEXT,
      app_version    TEXT,
      schema_version INTEGER
    )''',
    '''
    CREATE TABLE local_setting_keys (
      key TEXT PRIMARY KEY
    ) WITHOUT ROWID''',
  ];

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';
  static const String _user = '(SELECT user_id FROM local_state WHERE id = 1)';

  /// The triggers of version 13 that read the device, made again for the
  /// device NUMBER; and the owner of a card code.
  static const List<String> _guards = [
    '''
    CREATE TRIGGER trg_invoice_void_stamp AFTER UPDATE OF voided_at ON invoices
    WHEN $_live AND OLD.voided_at IS NULL AND NEW.voided_at IS NOT NULL
    BEGIN
      UPDATE invoices SET
        voided_by_user_id = COALESCE(NEW.voided_by_user_id, $_user),
        void_shift_id = COALESCE(NEW.void_shift_id, ${SyncSchema.openShiftSql})
      WHERE id = NEW.id;
    END''',
    // In a shop with several devices a code is sold by its owner only —
    // the last line of defence behind `VoucherRepository`'s own rule. (The
    // sync copies another device's sale with the triggers standing still.)
    '''
    CREATE TRIGGER trg_voucher_sold_owner
    BEFORE UPDATE OF status ON voucher_codes
    WHEN $_live AND ${SyncSchema.pairedSql}
      AND NEW.status = 'SOLD' AND OLD.status IS NOT 'SOLD'
      AND NEW.reserved_device_id IS NOT ${SyncSchema.deviceSql}
    BEGIN
      SELECT RAISE(ABORT, '${SyncSchema.codeNotOwnedError}');
    END''',
  ];

  static const List<String> _indexes = [
    'CREATE INDEX idx_invoices_series ON invoices(series_no)',
  ];

  /// Runs [action] with the trigger [name] out of the way, and puts it back
  /// with the very text it was made with.
  static Future<void> _withoutTrigger(
    DatabaseExecutor db,
    String name,
    Future<void> Function() action,
  ) async {
    final rows = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = ?",
      [name],
    );
    if (rows.isEmpty) {
      await action();
      return;
    }
    await db.execute('DROP TRIGGER "$name"');
    await action();
    await db.execute(rows.first['sql']! as String);
  }

  @override
  Future<void> apply(DatabaseExecutor db) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final statement in _localState) {
      await db.execute(statement);
    }

    // The version-13 sync triggers go first: nothing below is a change a
    // device made, and every one of them is made again at the end.
    for (final table in _tables13) {
      for (final event in const ['ai', 'au', 'ad']) {
        await db.execute(
          'DROP TRIGGER IF EXISTS ${SyncSchema.triggerName(table, event)}',
        );
      }
    }
    await db.execute('DROP TRIGGER IF EXISTS trg_invoice_void_stamp');

    // Links the schema never declared, into tables whose ids come back
    // (`SyncSchema.softLinks`): those that point at nothing — and those
    // that point at a row which cannot be the one that was meant — are
    // cleared once, here; from now on the database keeps them honest
    // itself. What went is said in one line of the audit log: device 0's
    // own row like every row here (its id and its device are given with
    // all the others, below), written by nobody.
    final repaired = await SoftLinkRepair.run(db);
    if (repaired.total > 0) {
      await db.insert('audit_log', {
        'created_at': now,
        'action': SoftLinkRepair.auditAction,
        'details': repaired.detailsJson,
        'row_version': 1,
        'updated_at': now,
      });
    }
    await SyncSchema.clearDanglingSoftLinks(db);

    // New ids. The ledger's "an entry's identity is set once" and "a closed
    // shift is never edited" are right at any other time; they stand aside
    // for this one statement and come back as they were.
    for (final table in _tables13) {
      await db.execute('DROP INDEX IF EXISTS idx_${table}_uuid');
      final guard = switch (table) {
        'debt_transactions' => 'trg_debt_identity_frozen',
        'shifts' => 'trg_shift_closed_frozen',
        _ => null,
      };
      Future<void> renew() async {
        await db.execute(
          'UPDATE "$table" SET '
          'uuid = ${SyncSchema.timeUuidSql('COALESCE(created_at, $now)')}, '
          "device_id = '0'"
          '${table == 'shifts' ? ", opened_device_id = '0'" : ''}',
        );
      }

      if (guard == null) {
        await renew();
      } else {
        await _withoutTrigger(db, guard, renew);
      }
      await db.execute(SyncSchema.uuidIndex(table));
    }

    // The change log and the tombstones: nobody had read them. They start
    // again, empty, in their compact form — and so do the two counters that
    // spoke of the old sequence.
    await db.execute('DROP INDEX IF EXISTS idx_deleted_rows_at');
    await db.execute('DROP TABLE change_log');
    await db.execute('DROP TABLE deleted_rows');
    await db.delete(
      'counters',
      where: 'name IN (?, ?)',
      whereArgs: const ['change_log_floor', 'change_log_compacted'],
    );
    for (final statement in _newTables) {
      await db.execute(statement);
    }
    for (final key in localSettingKeys) {
      await db.insert('local_setting_keys', {'key': key});
    }

    for (final table in [..._tables13, 'devices']) {
      if (table == 'devices') await db.execute(SyncSchema.uuidIndex(table));
      await SyncSchema.installTriggers(db, table);
    }
    for (final statement in _guards) {
      await db.execute(statement);
    }
    for (final statement in SyncSchema.softLinkIndexes) {
      await db.execute(statement);
    }
    for (final statement in SyncSchema.softLinkTriggers()) {
      await db.execute(statement);
    }
    for (final statement in _indexes) {
      await db.execute(statement);
    }

    // A database that holds a shop is rewritten once after it is open
    // (see the class comment). Not an empty one: a new install runs this
    // same step and has nothing to give back.
    final shop = await db.rawQuery(
      'SELECT (EXISTS (SELECT 1 FROM invoices) '
      'OR EXISTS (SELECT 1 FROM products) '
      'OR EXISTS (SELECT 1 FROM customers)) AS shop',
    );
    if (shop.first['shop'] == 1) {
      await db.insert('counters', {'name': vacuumCounter, 'value': vacuumDue});
    }
  }
}
