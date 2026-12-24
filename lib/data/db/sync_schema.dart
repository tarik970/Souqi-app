import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

/// WHAT MAKES A ROW ADDRESSABLE FROM ANOTHER DEVICE, AND WHAT RECORDS THAT
/// IT CHANGED (schema version 14, app 1.4.0 — the shape the multi-device
/// sync reads; version 13 laid the groundwork with other ids, see
/// migration_v14.dart for what changed and why).
///
/// EVERY SYNCHRONISABLE TABLE ([tables]) HAS
/// - `uuid`: the row's identity across devices — 16 BYTES, time-ordered:
///   6 bytes of time (42 bits of milliseconds, 7 bits a byte) and 10 random
///   bytes ([timeUuidSql], [newUuid]). UNIQUE. New rows land at the end of
///   the index instead of all over it. Inside one database everything still
///   refers to rows by `id`; ids never leave the device.
/// - `device_id`: the NUMBER of the device that wrote the row last (0 = the
///   first device of a shop — every shop that never paired). The column was
///   declared TEXT in version 13 and SQLite keeps what such a column is
///   given as text: it holds '0', '1', … — compare it with [deviceSql],
///   never with a bare number.
/// - `row_version`: 1 when the row is made, +1 with every change.
/// - `created_at` / `updated_at`: epoch milliseconds, UTC, in SHOP TIME
///   ([shopNowSql]). A table that already had one of them keeps its own
///   meaning (an invoice's `created_at` is the date of the sale).
/// - `created_by_user_id` / `updated_by_user_id`: the user who was signed
///   in (`local_state.user_id`); NULL in a shop without users.
///
/// NOBODY WRITES THEM BY HAND. Three triggers per table do: after an insert
/// the row gets its uuid, device, version 1 and its author; after an update
/// the version goes up; after a delete a TOMBSTONE is left in `deleted_rows`
/// (the row's uuid, when, by which device, its last version + 1). All three
/// add a line to `change_log`.
///
/// WHAT IS A CHANGE. The update trigger works out WHICH columns changed — a
/// bit per column, in the table's own column order ([mergeColumns]) — and
/// writes that mask on its log line (`cols`): two devices that changed
/// different columns of one row can then both be right. An update that
/// changes nothing is no change: no version, no line. Neither is a link a
/// deleted parent cleared (`ON DELETE SET NULL` — deleting one product with
/// 5,000 old invoice lines writes one line, not 5,001): every device clears
/// its own links when the parent's tombstone reaches it.
///
/// `local_state` (one row, id 1) is THIS DEVICE: its id and number, its
/// name, its number prefix, its role in the shop, who is signed in, and
/// `paused`. A database file WITHOUT that row is not a device's live
/// database — a backup's snapshot, an archive file — and there the triggers
/// do nothing at all (their WHEN reads NULL). The same switch, `paused = 1`,
/// is how a restore and the sync itself write rows without logging them as
/// changes made here.
///
/// WHAT A DEVICE MAY NOT WRITE. `local_state.ro_mask` has one bit per table
/// ([tableNo]): with the bit set, the table's sync triggers refuse the write
/// ([hubOnlyError]). 0 on every device that is not a client of a shop. It is
/// how a client is kept from changing what only the Hub may change in this
/// version — in the database, so no screen can forget it. Rows the sync
/// itself writes pass (the triggers stand still then).
abstract final class SyncSchema {
  /// The tables whose rows travel between devices, parents first.
  static const List<String> tables = [
    'settings',
    'currencies',
    'units',
    'product_groups',
    'suppliers',
    'stock_locations',
    'products',
    'product_packages',
    'price_levels',
    'product_level_prices',
    'package_level_prices',
    'stock_rules',
    'customers',
    'customer_accounts',
    'customer_prices',
    'roles',
    'users',
    'devices',
    'shifts',
    'shift_cash',
    'cash_movements',
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
    'purchase_orders',
    'purchase_order_items',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'voucher_batches',
    'voucher_codes',
    'debt_transactions',
    'supplier_transactions',
    'stocktakes',
    'stocktake_lines',
    'stock_transfers',
    'stock_transfer_items',
    'transfer_receipts',
    'transfer_receipt_items',
    'stock_movements',
    'expense_categories',
    'recurring_expenses',
    'expenses',
    'archive_runs',
    'archived_days',
    'archived_stock',
    'archived_costs',
    'audit_log',
  ];

  /// THE NUMBER OF EACH TABLE — what `change_log.tbl` and `deleted_rows.tbl`
  /// hold, what travels on the wire, and the table's bit in
  /// `local_state.ro_mask`. NEVER RENUMBER ONE, NEVER REUSE ONE: a new
  /// table takes the next number (at most 62).
  static const Map<String, int> tableNo = {
    'settings': 1,
    'currencies': 2,
    'units': 3,
    'products': 4,
    'product_packages': 5,
    'price_levels': 6,
    'product_level_prices': 7,
    'package_level_prices': 8,
    'customers': 9,
    'customer_accounts': 10,
    'customer_prices': 11,
    'roles': 12,
    'users': 13,
    'shifts': 14,
    'shift_cash': 15,
    'cash_movements': 16,
    'invoices': 17,
    'invoice_items': 18,
    'invoice_returns': 19,
    'invoice_return_items': 20,
    'voucher_batches': 21,
    'voucher_codes': 22,
    'debt_transactions': 23,
    'expense_categories': 24,
    'recurring_expenses': 25,
    'expenses': 26,
    'archive_runs': 27,
    'archived_days': 28,
    'audit_log': 29,
    'devices': 30,
    // Schema 15 (stock).
    'stock_locations': 31,
    'stock_rules': 32,
    'suppliers': 33,
    'stock_movements': 34,
    'stocktakes': 35,
    'stocktake_lines': 36,
    'stock_transfers': 37,
    'stock_transfer_items': 38,
    'transfer_receipts': 39,
    'transfer_receipt_items': 40,
    'purchases': 41,
    'purchase_items': 42,
    'purchase_returns': 43,
    'purchase_return_items': 44,
    'supplier_transactions': 45,
    // Schema 17: what was ordered.
    'purchase_orders': 46,
    'purchase_order_items': 47,
    // Schema 18: what the movements of an archived year added up to, and
    // what the products cost on average at its end.
    'archived_stock': 48,
    'archived_costs': 49,
    'product_groups': 50,
  };

  /// The table a number stands for; null for a number this version of the
  /// app does not know.
  static String? tableOf(int number) => _tableByNo[number];

  static final Map<int, String> _tableByNo = {
    for (final MapEntry(key: table, value: number) in tableNo.entries)
      number: table,
  };

  /// `change_log.op`.
  static const int opInsert = 1;
  static const int opUpdate = 2;
  static const int opDelete = 3;

  /// The letter the app has always used for an operation.
  static String opLetter(int op) => switch (op) {
        opInsert => 'I',
        opUpdate => 'U',
        opDelete => 'D',
        _ => '?',
      };

  /// The tables that belong to ONE device and never travel: the device's
  /// own state and counters, the lock-out counters of the users' PINs, the
  /// one-step undo records of the bulk price and cost changes, the change
  /// log itself, and what this device knows about the sync (its cursors,
  /// the Hub's list of devices that may connect, which settings stay here).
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
    'sync_state',
    'sync_peers',
    'local_setting_keys',
    // What the stock movements add up to on this device, and a delivery
    // that is still being typed in (schema 15).
    'stock_levels',
    'stock_costs',
    'stock_drafts',
    // The last Excel import and what it changed (schema 17).
    'import_runs',
    'import_rows',
  ];

  /// The columns every table of [tables] has (added when missing). `uuid`
  /// and `device_id` keep the type version 13 declared them with — a column
  /// cannot be retyped on SQLite 3.9, and a BLOB in a TEXT column is stored
  /// as a BLOB.
  static const Map<String, String> columns = {
    'uuid': 'TEXT',
    'device_id': 'TEXT',
    'row_version': 'INTEGER',
    'created_at': 'INTEGER',
    'updated_at': 'INTEGER',
    'created_by_user_id': 'INTEGER',
    'updated_by_user_id': 'INTEGER',
  };

  /// What the triggers keep about a row: never part of "what changed".
  /// (`created_at` is NOT here: it is the date of a sale, of a ledger
  /// entry.)
  static const Set<String> bookkeepingColumns = {
    'id',
    'uuid',
    'device_id',
    'row_version',
    'updated_at',
    'created_by_user_id',
    'updated_by_user_id',
  };

  /// The length of a row id.
  static const int uuidLength = 16;

  /// A new time-ordered row id for the moment [timeSql] (epoch
  /// milliseconds), in SQL that runs on SQLite 3.9.
  ///
  /// THE OUTER CAST IS NOT DECORATION: before SQLite 3.3x, `blob || blob`
  /// is a value typed TEXT. Without the cast the id would be stored as text
  /// on exactly the old phones, and would then no longer equal the same 16
  /// bytes bound as a BLOB.
  static String timeUuidSql(String timeSql) => 'CAST(char('
      '(($timeSql) >> 35) & 127, (($timeSql) >> 28) & 127, '
      '(($timeSql) >> 21) & 127, (($timeSql) >> 14) & 127, '
      '(($timeSql) >> 7) & 127, ($timeSql) & 127) '
      '|| randomblob(10) AS BLOB)';

  /// Now, epoch milliseconds UTC, on this device's own clock, in SQL.
  static const String nowSql =
      "CAST((julianday('now') - 2440587.5) * 86400000.0 AS INTEGER)";

  /// Now in SHOP TIME: this device's clock plus what it differs from the
  /// Hub's by (`local_state.clock_offset_ms`; 0 on a device that is not a
  /// client). What every stamp the triggers write uses.
  static const String shopNowSql = '($nowSql + '
      '(SELECT clock_offset_ms FROM local_state WHERE id = 1))';

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';

  /// This device's number AS A ROW'S `device_id` HOLDS IT (text).
  static const String deviceSql =
      '(SELECT CAST(device_no AS TEXT) FROM local_state WHERE id = 1)';

  /// This device's number, for the integer columns of the log tables.
  static const String deviceNoSql =
      '(SELECT device_no FROM local_state WHERE id = 1)';
  static const String _user = '(SELECT user_id FROM local_state WHERE id = 1)';

  /// Whether this device is part of a shop with several devices (its Hub or
  /// one of its clients).
  static const String pairedSql =
      "(SELECT role FROM local_state WHERE id = 1) != 'S'";

  /// What a write refused by `local_state.ro_mask` fails with.
  static const String hubOnlyError = 'souqi:hub_only';

  /// WHAT A CLIENT WRITES ITSELF AND SENDS UP TO THE HUB (app 1.4b): its
  /// sales and their returns, the ledger (a sale on credit, a payment), its
  /// expenses, its own shifts and their cash, products and their prices,
  /// customers and (app 1.4.3) their accounts — a renewal is a sale like
  /// any other —, and its audit lines. Every other table is the Hub's and
  /// only read on a client ([clientReadOnlyMask]): the shop's settings,
  /// units, price levels, currencies, special prices, users and roles,
  /// loading card codes, expense categories, the archive.
  ///
  /// App 1.4a had only the first four and the audit log. A client's
  /// `ro_mask` is made to say what THIS version allows at every start
  /// (`SyncRepository.adoptVersion`) — no schema step.
  static const Set<String> clientWritable = {
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
    'audit_log',
    'debt_transactions',
    'expenses',
    'shifts',
    'shift_cash',
    'cash_movements',
    'products',
    'product_packages',
    'product_level_prices',
    'package_level_prices',
    'customers',
    // App 1.4.2: a client marks the card codes it was handed as sold, and
    // gives unsold ones back. (Loading codes stays the Hub's: a batch is
    // not a client's to write, and the Hub takes no new code from one.)
    'voucher_codes',
    // App 1.4.3: a counter makes and changes a customer's accounts, and a
    // renewal sold on it moves the account's dates there and then (two
    // devices that renew the same account while apart: `RenewalChain`).
    'customer_accounts',
    // App 2.0.0: what a counter sells, takes back, counts and writes off
    // moves goods. (Locations and minimum levels stay the main device's.)
    // App 2.0.1: it receives goods, pays suppliers, and makes product groups
    // as it makes products. The papers of transfers and stocktakes are made
    // by the versions that have their screens.
    'stock_movements',
    'product_groups',
    'suppliers',
    'stocktakes',
    'stocktake_lines',
    'stock_transfers',
    'stock_transfer_items',
    'transfer_receipts',
    'transfer_receipt_items',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'supplier_transactions',
    // App 2.0.6: a counter orders goods and cancels an order.
    'purchase_orders',
    'purchase_order_items',
  };

  /// What app 1.4a let a client write: the tables whose rows a client that
  /// comes from 1.4.0 made itself and never sent.
  static const Set<String> clientWritable14a = {
    'invoices',
    'invoice_items',
    'invoice_returns',
    'invoice_return_items',
    'audit_log',
  };

  /// `local_state.ro_mask` of a client: the bit of every table that is not
  /// in [clientWritable].
  static int get clientReadOnlyMask {
    var mask = 0;
    for (final MapEntry(key: table, value: number) in tableNo.entries) {
      if (!clientWritable.contains(table)) mask |= 1 << number;
    }
    return mask;
  }

  /// What marking a card code SOLD on a device that does not own it fails
  /// with.
  static const String codeNotOwnedError = 'souqi:code_not_owned';

  /// The open shift of whoever is signed in on this device (NULL = none):
  /// what "attached to the open shift" means for every row that moves cash.
  static const String openShiftSql = '(SELECT s.id FROM shifts s '
      'WHERE s.closed_at IS NULL '
      'AND s.owner_key = COALESCE($_user, 0) '
      'AND s.opened_device_id = $deviceSql LIMIT 1)';

  static const String _userName = '(SELECT u.name FROM users u '
      'WHERE u.id = $_user)';
  static const String _prefix =
      "NULLIF((SELECT number_prefix FROM local_state WHERE id = 1), '')";

  /// How many numbers one device has: a stored document number is
  /// `device number × this + the number in the device's own series`
  /// (`deviceNumberSpan` in lib/core/format/document_number.dart is the
  /// same value for Dart).
  static const int numberSpan = 1000000000;

  /// What the insert trigger of a table sets beside the common columns —
  /// each only when the insert itself left it NULL.
  static const Map<String, Map<String, String>> insertStamps = {
    'invoices': {
      'cashier_name': _userName,
      'shift_id': openShiftSql,
      'series_prefix': _prefix,
      // The number in this device's own series: what a paper shows.
      'series_no': 'NEW.invoice_no % $numberSpan',
    },
    'invoice_returns': {
      'cashier_name': _userName,
      'shift_id': openShiftSql,
      'series_prefix': _prefix,
      'series_no': 'NEW.return_no % $numberSpan',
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
      'series_no': 'NEW.receipt_no % $numberSpan',
    },
    'expenses': {'shift_id': openShiftSql},
    'cash_movements': {'user_name': _userName},
    // Schema 15: the papers of the stock, numbered like every other.
    'purchases': {
      'user_name': _userName,
      'series_prefix': _prefix,
      'series_no': 'NEW.purchase_no % $numberSpan',
    },
    'purchase_orders': {
      'user_name': _userName,
      'series_prefix': _prefix,
      'series_no': 'NEW.order_no % $numberSpan',
    },
    'purchase_returns': {
      'user_name': _userName,
      'series_prefix': _prefix,
      'series_no': 'NEW.return_no % $numberSpan',
    },
    'stock_transfers': {
      'user_name': _userName,
      'series_prefix': _prefix,
      'series_no': 'NEW.transfer_no % $numberSpan',
    },
    'transfer_receipts': {
      'user_name': _userName,
      'series_prefix': _prefix,
      'series_no': 'NEW.receipt_no % $numberSpan',
    },
    'supplier_transactions': {
      'user_name': _userName,
      'shift_id': openShiftSql,
      'series_prefix': 'CASE WHEN NEW.receipt_no IS NOT NULL '
          'THEN $_prefix END',
      'series_no': 'NEW.receipt_no % $numberSpan',
    },
    // IN A SHOP WITH SEVERAL DEVICES EVERY CODE BELONGS TO ONE DEVICE: a
    // code loaded there is this device's at once. (Standalone: NULL, as it
    // always was.)
    'voucher_codes': {
      'reserved_device_id': 'CASE WHEN $pairedSql THEN $deviceSql END',
    },
  };

  /// THE TABLES WHOSE ROW IS ITS KEY, not its uuid: two devices that both
  /// set the Retail price of one product at level 3 made the SAME row. The
  /// expression is what the delete trigger writes into
  /// `deleted_rows.natural_key` (a parent appears by its uuid, in hex) — it
  /// runs while every parent still exists ([cascadeParents]).
  static const Map<String, String> naturalKeySql = {
    'settings': 'OLD.key',
    'currencies': 'OLD.code',
    'price_levels': 'CAST(OLD.id AS TEXT)',
    'product_level_prices':
        "(SELECT hex(p.uuid) FROM products p WHERE p.id = OLD.product_id) "
            "|| ':' || OLD.level_id",
    'package_level_prices': "(SELECT hex(p.uuid) FROM product_packages p "
        "WHERE p.id = OLD.package_id) || ':' || OLD.level_id",
    'customer_prices':
        "(SELECT hex(p.uuid) FROM customers p WHERE p.id = OLD.customer_id) "
            "|| ':' || "
            "(SELECT hex(p.uuid) FROM products p WHERE p.id = OLD.product_id) "
            "|| ':' || COALESCE((SELECT hex(p.uuid) FROM product_packages p "
            "WHERE p.id = OLD.package_id), '0')",
    'stock_rules':
        "(SELECT hex(p.uuid) FROM products p WHERE p.id = OLD.product_id) "
            "|| ':' || (SELECT hex(p.uuid) FROM stock_locations p "
            "WHERE p.id = OLD.location_id)",
    'shift_cash':
        "(SELECT hex(p.uuid) FROM shifts p WHERE p.id = OLD.shift_id) "
            "|| ':' || OLD.currency_code",
    'archived_days': "(SELECT hex(p.uuid) FROM archive_runs p "
        "WHERE p.id = OLD.archive_id) || ':' || OLD.day_start",
    'archived_stock': "(SELECT hex(p.uuid) FROM archive_runs p "
        "WHERE p.id = OLD.archive_id) || ':' || "
        "(SELECT hex(p.uuid) FROM products p WHERE p.id = OLD.product_id) "
        "|| ':' || (SELECT hex(p.uuid) FROM stock_locations p "
        "WHERE p.id = OLD.location_id)",
    'archived_costs': "(SELECT hex(p.uuid) FROM archive_runs p "
        "WHERE p.id = OLD.archive_id) || ':' || "
        "(SELECT hex(p.uuid) FROM products p WHERE p.id = OLD.product_id)",
  };

  /// A SETTING THAT STAYS ON THIS DEVICE (its key is in the local table
  /// `local_setting_keys` — the device and printer scopes of
  /// `SettingsKeys.scopeOf`): never logged as a change, never refused by
  /// `ro_mask`. [row] is NEW or OLD.
  static String _localSetting(String row) =>
      'EXISTS (SELECT 1 FROM local_setting_keys k WHERE k.key = $row.key)';

  /// A new time-ordered row id, made in Dart: the same layout as
  /// [timeUuidSql].
  static Uint8List newUuid({DateTime? at, Random? random}) {
    final source = random ?? Random.secure();
    final ms = (at ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final id = Uint8List(uuidLength);
    for (var i = 0; i < 6; i++) {
      id[i] = (ms >> (35 - 7 * i)) & 127;
    }
    for (var i = 6; i < uuidLength; i++) {
      id[i] = source.nextInt(256);
    }
    return id;
  }

  /// The moment a row id was made (to the millisecond, modulo 139 years).
  static DateTime uuidTime(Uint8List uuid) {
    var ms = 0;
    for (var i = 0; i < 6; i++) {
      ms = (ms << 7) | (uuid[i] & 127);
    }
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  /// Whether [value] is shaped like the row ids this app makes.
  static bool isUuid(Object? value) =>
      value is Uint8List && value.length == uuidLength;

  /// A row id as text (32 hex digits, lower case): for a log line, a
  /// message on the wire, a test. '' for anything that is not an id.
  static String uuidText(Object? value) {
    if (value is! List<int>) return '';
    final out = StringBuffer();
    for (final byte in value) {
      out.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString();
  }

  /// The id [text] spells ([uuidText]); null when it does not spell one.
  static Uint8List? uuidFromText(String? text) {
    if (text == null || text.length != uuidLength * 2) return null;
    final id = Uint8List(uuidLength);
    for (var i = 0; i < uuidLength; i++) {
      final byte = int.tryParse(text.substring(2 * i, 2 * i + 2), radix: 16);
      if (byte == null) return null;
      id[i] = byte;
    }
    return id;
  }

  static Future<List<String>> _columnsOf(
    DatabaseExecutor db,
    String table,
  ) async =>
      [
        for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
          row['name']! as String,
      ];

  /// Adds the columns of [columns] that [table] does not have yet.
  static Future<void> addColumns(DatabaseExecutor db, String table) async {
    final existing = (await _columnsOf(db, table)).toSet();
    for (final MapEntry(key: name, value: type) in columns.entries) {
      if (existing.contains(name)) continue;
      await db.execute('ALTER TABLE "$table" ADD COLUMN $name $type');
    }
  }

  /// THE COLUMNS OF [table] WHOSE CHANGE IS A CHANGE OF THE ROW, in the
  /// order of their bits in `change_log.cols` — the table's own column
  /// order without [bookkeepingColumns]. A column added by a later version
  /// comes last and takes the next bit; the table's triggers are then made
  /// again ([installTriggers]). Past bit 62 the columns share that bit.
  static Future<List<String>> mergeColumns(
    DatabaseExecutor db,
    String table,
  ) async =>
      [
        for (final column in await _columnsOf(db, table))
          if (!bookkeepingColumns.contains(column)) column,
      ];

  /// The bit of the [index]-th merge column.
  static int columnBit(int index) => index < 62 ? index : 62;

  /// The columns of [table] a deleted parent clears (`ON DELETE SET NULL`):
  /// column → (parent table, parent column).
  static Future<Map<String, (String, String)>> clearedByParent(
    DatabaseExecutor db,
    String table,
  ) async =>
      {
        for (final row
            in await db.rawQuery('PRAGMA foreign_key_list("$table")'))
          if ((row['on_delete'] as String?)?.toUpperCase() == 'SET NULL')
            row['from']! as String: (
              row['table']! as String,
              (row['to'] as String?) ?? 'id',
            ),
      };

  /// LINKS THE DATABASE DOES NOT KNOW AS LINKS (no `REFERENCES`), INTO A
  /// TABLE WHOSE IDS SQLITE HANDS OUT AGAIN (a plain `INTEGER PRIMARY KEY`:
  /// delete the newest product, and the next product gets its id).
  ///
  /// Left alone, such a link would outlive the row it points at and then
  /// point at whatever row got the id next — on this device only: another
  /// device knows rows by uuid, and has its own ids. So the database keeps
  /// them honest itself, on every device alike ([softLinkTriggers]): the
  /// link is cleared when its row goes, and an audit line written about a
  /// row that is already gone is stored without the link. Like a link an
  /// `ON DELETE SET NULL` cleared, that is no change of the child: every
  /// device does it for itself when the parent's tombstone reaches it.
  ///
  /// A link into a table with `AUTOINCREMENT` needs none of this: its id
  /// never comes back, and a link to a row that is gone stays what it is.
  /// test/data/sync_spec_test.dart fails when a link of this kind is added
  /// and is not listed here.
  static const List<SoftLink> softLinks = [
    SoftLink('audit_log', 'product_id', 'products'),
    SoftLink('audit_log', 'entity_id', 'products',
        whenColumn: 'entity_type', whenValue: 'product'),
    SoftLink('audit_log', 'entity_id', 'customers',
        whenColumn: 'entity_type', whenValue: 'customer'),
    SoftLink('audit_log', 'entity_id', 'voucher_batches',
        whenColumn: 'entity_type', whenValue: 'batch'),
    SoftLink('voucher_codes', 'sold_customer_id', 'customers'),
  ];

  /// The tables a row of which is written ABOUT another row — which may
  /// already be gone when the line is written (the audit line of a
  /// delete).
  static const Set<String> softLinkWrittenLate = {'audit_log'};

  /// What finds the rows a deleted parent leaves behind fast.
  static const List<String> softLinkIndexes = [
    'CREATE INDEX IF NOT EXISTS idx_audit_product ON audit_log(product_id) '
        'WHERE product_id IS NOT NULL',
    'CREATE INDEX IF NOT EXISTS idx_audit_entity '
        'ON audit_log(entity_id, entity_type) WHERE entity_id IS NOT NULL',
    'CREATE INDEX IF NOT EXISTS idx_codes_sold_customer '
        'ON voucher_codes(sold_customer_id) WHERE sold_customer_id IS NOT NULL',
  ];

  static String softLinkTriggerName(String table, String event) =>
      'trg_soft_links_${table}_$event';

  /// The triggers that keep [softLinks] honest. They do NOT ask whether
  /// the sync triggers stand still: a parent deleted by the sync, or in a
  /// restore, leaves the same links behind. (The one for a line written
  /// late only works in a device's live database — a backup's snapshot is
  /// filled table by table, and a line may be in before its product.)
  static List<String> softLinkTriggers() {
    final parents = <String>{for (final link in softLinks) link.parent};
    return [
      for (final parent in parents)
        '''
      CREATE TRIGGER ${softLinkTriggerName(parent, 'ad')}
      AFTER DELETE ON "$parent"
      BEGIN
        ${[
          for (final link in softLinks)
            if (link.parent == parent)
              'UPDATE "${link.table}" SET "${link.column}" = NULL '
                  'WHERE "${link.column}" = OLD.id${link.whenSql('')};',
        ].join('\n        ')}
      END''',
      for (final table in softLinkWrittenLate)
        '''
      CREATE TRIGGER ${softLinkTriggerName(table, 'ai')}
      AFTER INSERT ON "$table"
      WHEN EXISTS (SELECT 1 FROM local_state WHERE id = 1) AND (${[
          for (final column in _softColumns(table))
            '(NEW."$column" IS NOT NULL '
                'AND NOT ${_softThere(table, column, 'NEW')})',
        ].join('\n        OR ')})
      BEGIN
        UPDATE "$table" SET
          ${[
          for (final column in _softColumns(table))
            '"$column" = CASE WHEN ${_softThere(table, column, 'NEW')} '
                'THEN NEW."$column" END',
        ].join(',\n          ')}
        WHERE rowid = NEW.rowid;
      END''',
    ];
  }

  /// Clears every soft link that points at no row — once, for a database
  /// that was filled before the triggers were there.
  static Future<void> clearDanglingSoftLinks(DatabaseExecutor db) async {
    for (final link in softLinks) {
      await db.execute(
        'UPDATE "${link.table}" SET "${link.column}" = NULL '
        'WHERE "${link.column}" IS NOT NULL${link.whenSql('')} '
        'AND NOT EXISTS (SELECT 1 FROM "${link.parent}" p '
        'WHERE p.id = "${link.table}"."${link.column}")',
      );
    }
  }

  static List<String> _softColumns(String table) => [
        ...{
          for (final link in softLinks)
            if (link.table == table) link.column,
        },
      ];

  /// "The row [column] of [row] (`OLD` / `NEW`) points at is there" — true
  /// as well where the column is no link of this kind (an audit line about
  /// something else).
  static String _softThere(String table, String column, String row) {
    final each = [
      for (final link in softLinks)
        if (link.table == table && link.column == column)
          link.whenColumn == null
              ? 'EXISTS (SELECT 1 FROM "${link.parent}" p '
                  'WHERE p.id = $row."$column")'
              : '($row."${link.whenColumn}" IS NOT \'${link.whenValue}\' '
                  'OR EXISTS (SELECT 1 FROM "${link.parent}" p '
                  'WHERE p.id = $row."$column"))',
    ];
    // In brackets: what calls this writes `NOT` in front of it.
    return '(${each.join(' AND ')})';
  }

  /// Gives every row of [table] that has no uuid one, with version 1 and
  /// the device number [deviceNo] — rows written while the triggers were
  /// paused. Nothing else of a row changes: a missing `created_at` /
  /// `updated_at` becomes [at], an existing one stays.
  static Future<int> fill(
    DatabaseExecutor db,
    String table, {
    required int? deviceNo,
    required int at,
  }) =>
      db.rawUpdate(
        'UPDATE "$table" SET '
        'uuid = ${timeUuidSql('COALESCE(created_at, $at)')}, '
        'device_id = COALESCE(device_id, ?), '
        'row_version = COALESCE(row_version, 1), '
        'created_at = COALESCE(created_at, ?), '
        'updated_at = COALESCE(updated_at, ?) '
        'WHERE uuid IS NULL',
        [deviceNo?.toString(), at, at],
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

  /// On rows written while the triggers stood still: a document's number in
  /// the series is the series part of its number (what the insert trigger
  /// would have set).
  static Future<void> fillSeries(DatabaseExecutor db) async {
    await db.execute(
      'UPDATE invoices SET series_no = invoice_no % $numberSpan '
      'WHERE series_no IS NULL',
    );
    await db.execute(
      'UPDATE invoice_returns SET series_no = return_no % $numberSpan '
      'WHERE series_no IS NULL',
    );
    await db.execute(
      'UPDATE debt_transactions SET series_no = receipt_no % $numberSpan '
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
    'invoice_items': [
      'EXISTS (SELECT 1 FROM invoices p WHERE p.id = OLD.invoice_id)',
    ],
    'invoice_returns': [
      'EXISTS (SELECT 1 FROM invoices p WHERE p.id = OLD.invoice_id)',
    ],
    'invoice_return_items': [
      'EXISTS (SELECT 1 FROM invoice_returns p WHERE p.id = OLD.return_id)',
      'EXISTS (SELECT 1 FROM invoice_items p WHERE p.id = OLD.invoice_item_id)',
    ],
    'product_level_prices': [
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
      'EXISTS (SELECT 1 FROM price_levels p WHERE p.id = OLD.level_id)',
    ],
    'product_packages': [
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
    ],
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
    'stock_rules': [
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
      'EXISTS (SELECT 1 FROM stock_locations p WHERE p.id = OLD.location_id)',
    ],
    'purchase_items': [
      'EXISTS (SELECT 1 FROM purchases p WHERE p.id = OLD.purchase_id)',
    ],
    'purchase_order_items': [
      'EXISTS (SELECT 1 FROM purchase_orders p WHERE p.id = OLD.order_id)',
    ],
    'purchase_return_items': [
      'EXISTS (SELECT 1 FROM purchase_returns p '
          'WHERE p.id = OLD.purchase_return_id)',
    ],
    'stock_transfer_items': [
      'EXISTS (SELECT 1 FROM stock_transfers p WHERE p.id = OLD.transfer_id)',
    ],
    'transfer_receipt_items': [
      'EXISTS (SELECT 1 FROM transfer_receipts p WHERE p.id = OLD.receipt_id)',
    ],
    'archived_days': [
      'EXISTS (SELECT 1 FROM archive_runs p WHERE p.id = OLD.archive_id)',
    ],
    'archived_stock': [
      'EXISTS (SELECT 1 FROM archive_runs p WHERE p.id = OLD.archive_id)',
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
    ],
    'archived_costs': [
      'EXISTS (SELECT 1 FROM archive_runs p WHERE p.id = OLD.archive_id)',
      'EXISTS (SELECT 1 FROM products p WHERE p.id = OLD.product_id)',
    ],
  };

  /// The unique index on a table's uuid.
  static String uuidIndex(String table) =>
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_${table}_uuid ON "$table"(uuid)';

  static String triggerName(String table, String event) =>
      'trg_sync_${table}_$event';

  /// "Some column of the row changed", as a number: the mask of the
  /// changed [mergeColumns]. A link cleared BY ITS PARENT'S DELETE is not
  /// counted ([clearedByParent] — the parent is already gone when the
  /// child's trigger runs); the same link cleared by hand, its parent still
  /// there, is.
  static String _maskSql(
    String table,
    List<String> merge,
    Map<String, (String, String)> cleared,
  ) {
    final soft = _softColumns(table);
    final terms = <String>[];
    for (var i = 0; i < merge.length; i++) {
      final column = merge[i];
      final parent = cleared[column];
      // "The row the link pointed at is still there."
      final there = parent != null
          ? 'EXISTS (SELECT 1 FROM "${parent.$1}" p '
              'WHERE p."${parent.$2}" = OLD."$column")'
          : soft.contains(column)
              ? '(${_softThere(table, column, 'OLD')})'
              : null;
      final changed = there == null
          ? 'NEW."$column" IS NOT OLD."$column"'
          : '(NEW."$column" IS NOT OLD."$column" AND '
              '(NEW."$column" IS NOT NULL OR $there))';
      final bit = columnBit(i);
      terms.add(bit == 0 ? '($changed)' : '(($changed) << $bit)');
    }
    return terms.isEmpty ? '0' : '(${terms.join(' | ')})';
  }

  /// The three triggers of [table] — after insert, after update, after
  /// delete — for the columns the table has NOW.
  static Future<List<String>> triggers(
    DatabaseExecutor db,
    String table,
  ) async {
    final number = tableNo[table];
    if (number == null) {
      throw ArgumentError.value(table, 'table', 'not a sync table');
    }
    final merge = await mergeColumns(db, table);
    final mask = _maskSql(table, merge, await clearedByParent(db, table));
    final stamps = insertStamps[table] ?? const <String, String>{};
    final extra = [
      for (final MapEntry(key: column, value: sql) in stamps.entries)
        '$column = COALESCE(NEW.$column, $sql)',
    ];
    final parents = [
      for (final condition in cascadeParents[table] ?? const <String>[])
        ' AND $condition',
    ].join();
    // Settings: a key that stays on this device is nobody else's business.
    final isSettings = table == 'settings';
    final sharedNew = isSettings ? ' AND NOT ${_localSetting('NEW')}' : '';
    final sharedOld = isSettings ? ' AND NOT ${_localSetting('OLD')}' : '';
    String guard(String shared) => "SELECT RAISE(ABORT, '$hubOnlyError') "
        'WHERE (((SELECT ro_mask FROM local_state WHERE id = 1) '
        '>> $number) & 1) = 1$shared;';
    final naturalKey = naturalKeySql[table] ?? 'NULL';
    return [
      // A row inserted WITH a uuid (a restore's fix-up, the sync) keeps
      // it; everything is only filled where the insert left NULL.
      '''
      CREATE TRIGGER ${triggerName(table, 'ai')} AFTER INSERT ON "$table"
      WHEN $_live
      BEGIN
        ${guard(sharedNew)}
        UPDATE "$table" SET
          uuid = COALESCE(NEW.uuid, ${timeUuidSql(shopNowSql)}),
          device_id = COALESCE(NEW.device_id, $deviceSql),
          row_version = COALESCE(NEW.row_version, 1),
          created_at = COALESCE(NEW.created_at, $shopNowSql),
          updated_at = COALESCE(NEW.updated_at, $shopNowSql),
          created_by_user_id = COALESCE(NEW.created_by_user_id, $_user)${extra.isEmpty ? '' : ',\n          ${extra.join(',\n          ')}'}
        WHERE rowid = NEW.rowid;
        INSERT INTO change_log (tbl, row_uuid, op, at, device_no)
          SELECT $number, t.uuid, $opInsert, $shopNowSql, $deviceNoSql
          FROM "$table" t WHERE t.rowid = NEW.rowid$sharedNew;
      END''',
      // Not for the insert trigger's own update (the row had no version
      // yet), not for this trigger's own (it changes the version), and not
      // for an update that changed nothing that counts (see _maskSql).
      // `updated_at` moves unless the statement set it itself.
      '''
      CREATE TRIGGER ${triggerName(table, 'au')} AFTER UPDATE ON "$table"
      WHEN $_live
        AND OLD.row_version IS NOT NULL
        AND NEW.row_version IS OLD.row_version
        AND $mask != 0$sharedNew
      BEGIN
        ${guard('')}
        UPDATE "$table" SET
          row_version = OLD.row_version + 1,
          updated_at = CASE WHEN NEW.updated_at IS OLD.updated_at
            THEN $shopNowSql ELSE NEW.updated_at END,
          device_id = $deviceSql,
          updated_by_user_id = $_user
        WHERE rowid = NEW.rowid;
        INSERT INTO change_log (tbl, row_uuid, op, at, device_no, cols)
          VALUES ($number, NEW.uuid, $opUpdate, $shopNowSql, $deviceNoSql,
                  $mask);
      END''',
      '''
      CREATE TRIGGER ${triggerName(table, 'ad')} AFTER DELETE ON "$table"
      WHEN $_live AND OLD.uuid IS NOT NULL$parents$sharedOld
      BEGIN
        ${guard('')}
        INSERT OR REPLACE INTO deleted_rows
          (tbl, row_uuid, row_version, deleted_at, device_no,
           deleted_by_user_id, natural_key)
          VALUES ($number, OLD.uuid, COALESCE(OLD.row_version, 0) + 1,
                  $shopNowSql, $deviceNoSql, $_user, $naturalKey);
        INSERT INTO change_log (tbl, row_uuid, op, at, device_no)
          VALUES ($number, OLD.uuid, $opDelete, $shopNowSql, $deviceNoSql);
      END''',
    ];
  }

  /// (Re)makes the three triggers of [table] — after a version step gave
  /// the table a column, or changed what the triggers do.
  static Future<void> installTriggers(DatabaseExecutor db, String table) async {
    for (final event in const ['ai', 'au', 'ad']) {
      await db.execute('DROP TRIGGER IF EXISTS ${triggerName(table, event)}');
    }
    for (final trigger in await triggers(db, table)) {
      await db.execute(trigger);
    }
  }

  /// Everything [table] needs to be a synchronisable table: the columns,
  /// a uuid for the rows it already holds, the unique index, the triggers.
  static Future<void> install(
    DatabaseExecutor db,
    String table, {
    required int? deviceNo,
    required int at,
  }) async {
    await addColumns(db, table);
    await fill(db, table, deviceNo: deviceNo, at: at);
    await db.execute(uuidIndex(table));
    await installTriggers(db, table);
  }
}

/// One link of [SyncSchema.softLinks]: `table.column` holds the id of a row
/// of [parent] — only in the rows whose [whenColumn] is [whenValue], where
/// one is given.
class SoftLink {
  const SoftLink(
    this.table,
    this.column,
    this.parent, {
    this.whenColumn,
    this.whenValue,
  });

  final String table;
  final String column;
  final String parent;
  final String? whenColumn;
  final String? whenValue;

  /// ` AND <row>."type" = 'value'`, or nothing. [row]: `OLD.` / `NEW.` / ''.
  String whenSql(String row) =>
      whenColumn == null ? '' : " AND $row\"$whenColumn\" = '$whenValue'";
}
