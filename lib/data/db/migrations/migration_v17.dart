import 'package:sqflite/sqflite.dart';

import '../sync_schema.dart';
import 'migration.dart';

/// WHAT TO ORDER, EXPIRY AND THE EXCEL IMPORT (app 2.0.6,
/// docs/inventory-design.md §11, §17.1).
///
/// - `purchase_orders` and `purchase_order_items`: what the shop asked a
///   supplier for. An order moves no stock and writes no debt. How much of
///   a line is STILL OPEN is never stored: it is what was ordered minus what
///   the purchases that stand say was received for it
///   (`purchase_items.order_item_id`) — so a purchase that is voided opens
///   the line again, on every device alike.
/// - `expires_at` on a count (`stock_movements`, `stocktake_lines`): the
///   date on the packages that were counted. A purchase line had one since
///   schema 15. `dated_thousandths`: how many of the counted ones carry it,
///   when a second shelf was added to the count; empty = all of them.
/// - A COUNT CAN BE TAKEN BACK (the undo of an import): a `REVERSAL` that
///   names it. The count is then none — the level's `counted_at` is that of
///   the count before it, or empty. Such a REVERSAL may be of quantity 0 (an
///   opening count that changed nothing).
/// - THIS DEVICE'S OWN: `import_runs` and `import_rows`, the last Excel
///   import with what every row changed — what "Undo the import" reads. Like
///   the undo of the bulk price changes it never travels.
///
/// NOT ONE ROW CHANGES: new columns are empty, nothing is logged.
class MigrationV17 implements Migration {
  const MigrationV17();

  @override
  int get version => 17;

  static const List<String> newTables = [
    'purchase_orders',
    'purchase_order_items',
  ];

  static const List<String> _tables = [
    '''
    CREATE TABLE purchase_orders (
      id                   INTEGER PRIMARY KEY AUTOINCREMENT,
      order_no             INTEGER NOT NULL UNIQUE,
      series_no            INTEGER,
      series_prefix        TEXT,
      supplier_id          INTEGER NOT NULL REFERENCES suppliers(id),
      supplier_name        TEXT,
      ordered_at           INTEGER NOT NULL,
      currency_code        TEXT,
      user_name            TEXT,
      note                 TEXT,
      cancelled_at         INTEGER,
      cancel_reason        TEXT,
      cancelled_by_user_id INTEGER
    )''',
    '''
    CREATE TABLE purchase_order_items (
      id                         INTEGER PRIMARY KEY AUTOINCREMENT,
      order_id                   INTEGER NOT NULL
                                 REFERENCES purchase_orders(id)
                                 ON DELETE CASCADE,
      product_id                 INTEGER REFERENCES products(id)
                                 ON DELETE SET NULL,
      package_id                 INTEGER REFERENCES product_packages(id)
                                 ON DELETE SET NULL,
      sort_order                 INTEGER NOT NULL DEFAULT 0,
      product_name               TEXT NOT NULL,
      product_code               TEXT,
      unit_name                  TEXT,
      qty_thousandths            INTEGER NOT NULL CHECK (qty_thousandths > 0),
      package_factor_thousandths INTEGER,
      base_qty_thousandths       INTEGER NOT NULL
                                 CHECK (base_qty_thousandths > 0),
      base_unit_name             TEXT,
      unit_price_minor           INTEGER
    )''',
    '''
    CREATE TABLE import_runs (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      file_name    TEXT NOT NULL,
      status       TEXT NOT NULL,
      options      TEXT NOT NULL,
      row_count    INTEGER NOT NULL DEFAULT 0,
      record       TEXT,
      created_at   INTEGER NOT NULL,
      finished_at  INTEGER,
      undone_at    INTEGER
    )''',
    // `content`: the checked row, as JSON; `record`: what it changed.
    '''
    CREATE TABLE import_rows (
      run_id     INTEGER NOT NULL REFERENCES import_runs(id) ON DELETE CASCADE,
      row_no     INTEGER NOT NULL,
      status     INTEGER NOT NULL DEFAULT 0,
      content    TEXT NOT NULL,
      record     TEXT,
      PRIMARY KEY (run_id, row_no)
    ) WITHOUT ROWID''',
  ];

  static const List<String> _columns = [
    'ALTER TABLE purchase_items ADD COLUMN order_item_id INTEGER '
        'REFERENCES purchase_order_items(id)',
    'ALTER TABLE stock_movements ADD COLUMN expires_at INTEGER',
    'ALTER TABLE stock_movements ADD COLUMN dated_thousandths INTEGER',
    'ALTER TABLE stocktake_lines ADD COLUMN expires_at INTEGER',
  ];

  static const List<String> _changed = [
    'purchase_items',
    'stock_movements',
    'stocktake_lines',
  ];

  static const List<String> _indexes = [
    'CREATE INDEX idx_purchase_orders_supplier '
        'ON purchase_orders(supplier_id, ordered_at)',
    'CREATE INDEX idx_purchase_orders_date ON purchase_orders(ordered_at)',
    'CREATE INDEX idx_purchase_order_items '
        'ON purchase_order_items(order_id)',
    'CREATE INDEX idx_purchase_order_items_product '
        'ON purchase_order_items(product_id) WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_purchase_order_items_package '
        'ON purchase_order_items(package_id) WHERE package_id IS NOT NULL',
    // What has a date on it: few rows, looked for among many.
    'CREATE INDEX idx_purchase_items_expires '
        'ON purchase_items(product_id, expires_at) '
        'WHERE expires_at IS NOT NULL',
    'CREATE INDEX idx_stock_movements_expires '
        'ON stock_movements(product_id, expires_at) '
        'WHERE expires_at IS NOT NULL',
    'CREATE INDEX idx_stocktake_lines_expires '
        'ON stocktake_lines(product_id, expires_at) '
        'WHERE expires_at IS NOT NULL',
    'CREATE INDEX idx_purchase_items_order ON purchase_items(order_item_id) '
        'WHERE order_item_id IS NOT NULL',
  ];

  // ---- What schema 15 made, made again -------------------------------------

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';
  static const String _device =
      'EXISTS (SELECT 1 FROM local_state WHERE id = 1)';

  static const List<String> _frozen = [
    'type',
    'moved_at',
    'location_id',
    'qty_thousandths',
    'base_unit_name',
    'counted_thousandths',
    'unit_cost_e6',
    'cost_currency_code',
    'value_base_minor',
    'reason',
    'note',
    'doc_no',
    'purchase_item_id',
    'purchase_return_item_id',
    'transfer_item_id',
    'receipt_item_id',
    'stocktake_id',
    'reverses_id',
    'expires_at',
    'dated_thousandths',
  ];

  static String _same(List<String> columns) =>
      columns.map((c) => 'NEW.$c IS OLD.$c').join(' AND ');

  static const String _identity =
      '(OLD.uuid IS NULL OR NEW.uuid IS OLD.uuid) '
      'AND (OLD.created_by_user_id IS NULL '
      'OR NEW.created_by_user_id IS OLD.created_by_user_id)';

  static const List<String> _dropped = [
    'trg_stock_movement_check',
    'trg_stock_movement_frozen',
    'trg_stock_levels_ai',
    'trg_stock_levels_out',
    'trg_stock_levels_in',
    'trg_stock_levels_ad',
  ];

  static final List<String> _guards = [
    '''
    CREATE TRIGGER trg_stock_movement_check
    BEFORE INSERT ON stock_movements
    WHEN NOT COALESCE(CASE
      WHEN NEW.type = 'COST' THEN NEW.qty_thousandths = 0
      WHEN NEW.location_id IS NULL THEN 0
      WHEN NEW.type IN ('SALE', 'PURCHASE_VOID', 'PURCHASE_RETURN',
                        'TRANSFER_OUT', 'WRITE_OFF')
        THEN NEW.qty_thousandths < 0
      WHEN NEW.type IN ('SALE_VOID', 'RETURN', 'PURCHASE', 'TRANSFER_IN')
        THEN NEW.qty_thousandths > 0
      WHEN NEW.type IN ('OPENING', 'COUNT')
        THEN NEW.counted_thousandths IS NOT NULL
      WHEN NEW.type IN ('COUNT_FIX', 'MERGE')
        THEN NEW.qty_thousandths != 0
      WHEN NEW.type = 'REVERSAL'
        -- (The sync may write the row a moment before its link.)
        THEN NEW.qty_thousandths != 0 OR NEW.reverses_id IS NOT NULL
          OR (SELECT paused FROM local_state WHERE id = 1) IS NOT 0
      ELSE 0 END, 0)
    BEGIN
      SELECT RAISE(ABORT, 'not a stock movement');
    END''',
    '''
    CREATE TRIGGER trg_stock_movement_frozen
    BEFORE UPDATE ON stock_movements
    WHEN $_live AND NOT (${_same(_frozen)} AND $_identity
      AND (NEW.product_id IS OLD.product_id OR NEW.product_id IS NULL
           OR OLD.product_id IS NULL)
      AND (NEW.invoice_id IS OLD.invoice_id OR NEW.invoice_id IS NULL)
      AND (NEW.return_id IS OLD.return_id OR NEW.return_id IS NULL))
    BEGIN
      SELECT RAISE(ABORT, 'stock movements are never edited');
    END''',
  ];

  static const String _counts = "('OPENING', 'COUNT')";

  /// "Movement [row] (an alias) is a count nobody took back."
  static String standingCount(String row) =>
      '$row.type IN $_counts AND NOT EXISTS (SELECT 1 FROM stock_movements '
      "rv WHERE rv.reverses_id = $row.id AND rv.type = 'REVERSAL')";

  /// The latest count that stands, of the product and place of [row].
  static String _countedAt(String row) =>
      '(SELECT MAX(m.moved_at) FROM stock_movements m '
      'WHERE m.product_id = $row.product_id '
      'AND m.location_id = $row.location_id AND ${standingCount('m')})';

  static String _ensure(String row) => '''
      INSERT INTO stock_levels (product_id, location_id)
        SELECT $row.product_id, $row.location_id
        WHERE NOT EXISTS (SELECT 1 FROM stock_levels l
          WHERE l.product_id = $row.product_id
          AND l.location_id = $row.location_id);''';

  /// (Only a count, or something taken back, looks anything up: a sale costs
  /// what it did.)
  static String _add(String row) => '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths + $row.qty_thousandths,
        counted_at = CASE
          WHEN $row.type IN $_counts AND counted_at >= $row.moved_at
            THEN counted_at
          WHEN $row.type IN $_counts
            OR ($row.type = 'REVERSAL' AND $row.reverses_id IS NOT NULL)
            THEN ${_countedAt(row)}
          ELSE counted_at END,
        last_sale_at = CASE WHEN $row.type = 'SALE'
          AND (last_sale_at IS NULL OR last_sale_at < $row.moved_at)
          THEN $row.moved_at ELSE last_sale_at END
      WHERE product_id = $row.product_id AND location_id = $row.location_id;''';

  static final String _takeOff = '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths - OLD.qty_thousandths,
        counted_at = CASE WHEN OLD.type IN $_counts
          OR (OLD.type = 'REVERSAL' AND OLD.reverses_id IS NOT NULL)
          THEN ${_countedAt('OLD')} ELSE counted_at END,
        last_sale_at = CASE WHEN OLD.type = 'SALE' THEN
          (SELECT MAX(m.moved_at) FROM stock_movements m
           WHERE m.product_id = OLD.product_id
           AND m.location_id = OLD.location_id AND m.type = 'SALE')
          ELSE last_sale_at END
      WHERE product_id = OLD.product_id AND location_id = OLD.location_id;''';

  static const List<String> _moved = [
    'type',
    'moved_at',
    'location_id',
    'product_id',
    'qty_thousandths',
    'reverses_id',
  ];

  static final List<String> _levels = [
    '''
    CREATE TRIGGER trg_stock_levels_ai AFTER INSERT ON stock_movements
    WHEN $_device AND NEW.product_id IS NOT NULL
      AND NEW.location_id IS NOT NULL
    BEGIN
${_ensure('NEW')}
${_add('NEW')}
    END''',
    '''
    CREATE TRIGGER trg_stock_levels_out AFTER UPDATE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
      AND OLD.location_id IS NOT NULL
      AND NOT (${_same(_moved)})
    BEGIN
$_takeOff
    END''',
    '''
    CREATE TRIGGER trg_stock_levels_in AFTER UPDATE ON stock_movements
    WHEN $_device AND NEW.product_id IS NOT NULL
      AND NEW.location_id IS NOT NULL
      AND NOT (${_same(_moved)})
    BEGIN
${_ensure('NEW')}
${_add('NEW')}
    END''',
    '''
    CREATE TRIGGER trg_stock_levels_ad AFTER DELETE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
      AND OLD.location_id IS NOT NULL
    BEGIN
$_takeOff
    END''',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final trigger in _dropped) {
      await db.execute('DROP TRIGGER IF EXISTS $trigger');
    }
    for (final table in _changed) {
      for (final event in const ['ai', 'au', 'ad']) {
        await db.execute(
          'DROP TRIGGER IF EXISTS ${SyncSchema.triggerName(table, event)}',
        );
      }
    }
    for (final statement in [..._tables, ..._columns]) {
      await db.execute(statement);
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final table in newTables) {
      await SyncSchema.install(db, table, deviceNo: 0, at: now);
    }
    for (final table in _changed) {
      await SyncSchema.installTriggers(db, table);
    }
    for (final statement in [..._indexes, ..._guards, ..._levels]) {
      await db.execute(statement);
    }
  }
}
