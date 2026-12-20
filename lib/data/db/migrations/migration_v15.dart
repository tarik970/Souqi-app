import 'package:sqflite/sqflite.dart';

import '../sync_schema.dart';
import 'migration.dart';

/// Schema version 15: STOCK (app 2.0.0, docs/inventory-design.md). The tables
/// of phases 2.0a to 2.0c come at once, so that a shop with several devices
/// needs one step and not three (design §5.5) — 2.0a writes locations,
/// minimum levels and movements; purchases, suppliers, transfers, stocktakes
/// and product groups wait, empty, for the version that has their screens.
///
/// NOTHING A SHOP SEES CHANGES, AND NO ROW IS TOUCHED. New, empty tables and
/// new, empty columns — nothing is copied and nothing is filled, so the step
/// takes as long in a shop with 50,000 invoices as in an empty one. NO ROW
/// IS MADE either: every phone of a shop runs this step on its own database,
/// and each would make its own "Shop" location. The main device makes it
/// with the switch, and it travels.
///
/// NEW COLUMNS COME LAST, so the bits in the unsent lines of a counter's
/// change log keep their meaning (`SyncSchema.mergeColumns`): work a counter
/// did on 1.4 goes up after the update like any other.
///
/// THE LEDGER — `stock_movements`, like `debt_transactions`: written once,
/// never edited, never deleted ([_guards]). Three things may still happen to
/// a row: a link is emptied because the paper it names was deleted, and the
/// product is emptied or filled again (`ProductRevival`). The sync itself
/// writes with the guards standing still (`local_state.paused`): what the
/// main device holds is what every device gets, whatever it is.
/// Type, sign and location are checked by ONE TRIGGER and not by a CHECK: a
/// CHECK cannot be changed without building the table again (it happened to
/// the debt ledger twice).
///
/// WHAT IS ADDED UP — `stock_levels` (product and location: quantity, last
/// count, last sale) and `stock_costs` (average cost per product) belong to
/// THIS DEVICE: filled by [_levels] on every movement, also one the sync
/// writes; never sent; empty in a backup and in the copy a new device gets
/// (the triggers stand still in a file without a device row) and rebuilt
/// there (`StockLevels.rebuild`).
class MigrationV15 implements Migration {
  const MigrationV15();

  @override
  int get version => 15;

  /// The tables that gain a column: their sync triggers name every column
  /// and are made again.
  static const List<String> _changed = [
    'products',
    'devices',
    'invoices',
    'invoice_items',
    'invoice_return_items',
    'voucher_batches',
    'shift_cash',
  ];

  /// The new synchronisable tables, parents first.
  static const List<String> newTables = [
    'product_groups',
    'suppliers',
    'stock_locations',
    'stock_rules',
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
    'stock_movements',
  ];

  static const List<String> _tables = [
    // Drinks, dairy … (2.0b; the owner's decision on Q14).
    '''
    CREATE TABLE product_groups (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      name       TEXT NOT NULL,
      name_norm  TEXT NOT NULL,
      parent_id  INTEGER REFERENCES product_groups(id) ON DELETE SET NULL,
      color      INTEGER,
      sort_order INTEGER NOT NULL DEFAULT 0,
      is_active  INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))
    )''',
    '''
    CREATE TABLE suppliers (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      name          TEXT NOT NULL,
      name_norm     TEXT NOT NULL,
      phone         TEXT,
      phone_norm    TEXT,
      address       TEXT,
      notes         TEXT,
      currency_code TEXT,
      delivery_days INTEGER,
      is_cash       INTEGER NOT NULL DEFAULT 0 CHECK (is_cash IN (0,1)),
      is_active     INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))
    )''',
    // `kind`: SHOP, WAREHOUSE, VAN, TRANSIT. `below_zero`: WARN, FORBID,
    // OFF. An empty name of the shop is shown as "Shop" in the app's
    // language. Never deleted, only switched off.
    '''
    CREATE TABLE stock_locations (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      name          TEXT NOT NULL DEFAULT '',
      kind          TEXT NOT NULL,
      below_zero    TEXT NOT NULL DEFAULT 'WARN',
      needs_receipt INTEGER NOT NULL DEFAULT 0 CHECK (needs_receipt IN (0,1)),
      sort_order    INTEGER NOT NULL DEFAULT 0,
      is_active     INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1))
    )''',
    // "Warn below this" and "fill up to", per product AND location.
    '''
    CREATE TABLE stock_rules (
      id                INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id        INTEGER NOT NULL
                        REFERENCES products(id) ON DELETE CASCADE,
      location_id       INTEGER NOT NULL
                        REFERENCES stock_locations(id) ON DELETE CASCADE,
      min_thousandths   INTEGER CHECK (min_thousandths IS NULL
                                       OR min_thousandths >= 0),
      fill_to_thousandths INTEGER CHECK (fill_to_thousandths IS NULL
                                         OR fill_to_thousandths >= 0),
      UNIQUE (product_id, location_id)
    )''',
    // ---- Counting with several people (2.0c) ------------------------------
    '''
    CREATE TABLE stocktakes (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      name          TEXT NOT NULL DEFAULT '',
      location_id   INTEGER NOT NULL REFERENCES stock_locations(id),
      scope         TEXT NOT NULL DEFAULT 'ALL',
      part          TEXT,
      hide_expected INTEGER NOT NULL DEFAULT 1,
      status        TEXT NOT NULL DEFAULT 'OPEN',
      opened_at     INTEGER NOT NULL,
      applied_at    INTEGER,
      note          TEXT
    )''',
    '''
    CREATE TABLE stocktake_lines (
      id                  INTEGER PRIMARY KEY AUTOINCREMENT,
      stocktake_id        INTEGER NOT NULL REFERENCES stocktakes(id),
      product_id          INTEGER REFERENCES products(id) ON DELETE SET NULL,
      product_name        TEXT NOT NULL DEFAULT '',
      base_unit_name      TEXT,
      counted_thousandths INTEGER NOT NULL CHECK (counted_thousandths >= 0),
      counted_at          INTEGER NOT NULL,
      place               TEXT,
      replaces_id         INTEGER REFERENCES stocktake_lines(id)
    )''',
    // ---- Transfers (2.0c) -------------------------------------------------
    '''
    CREATE TABLE stock_transfers (
      id               INTEGER PRIMARY KEY AUTOINCREMENT,
      transfer_no      INTEGER NOT NULL UNIQUE,
      series_no        INTEGER,
      series_prefix    TEXT,
      from_location_id INTEGER NOT NULL REFERENCES stock_locations(id),
      to_location_id   INTEGER NOT NULL REFERENCES stock_locations(id),
      needs_receipt    INTEGER NOT NULL DEFAULT 1,
      sent_at          INTEGER NOT NULL,
      user_name        TEXT,
      note             TEXT
    )''',
    '''
    CREATE TABLE stock_transfer_items (
      id                         INTEGER PRIMARY KEY AUTOINCREMENT,
      transfer_id                INTEGER NOT NULL
                                 REFERENCES stock_transfers(id)
                                 ON DELETE CASCADE,
      product_id                 INTEGER REFERENCES products(id)
                                 ON DELETE SET NULL,
      sort_order                 INTEGER NOT NULL DEFAULT 0,
      product_name               TEXT NOT NULL,
      unit_name                  TEXT,
      qty_thousandths            INTEGER NOT NULL CHECK (qty_thousandths > 0),
      package_factor_thousandths INTEGER,
      base_qty_thousandths       INTEGER NOT NULL
                                 CHECK (base_qty_thousandths > 0),
      base_unit_name             TEXT
    )''',
    // What became of a transfer is a paper of its own, and neither side
    // changes the other's: RECEIVED, RETURNED (it never left, or was
    // cancelled: back to the sender), LOST.
    '''
    CREATE TABLE transfer_receipts (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      receipt_no    INTEGER NOT NULL UNIQUE,
      series_no     INTEGER,
      series_prefix TEXT,
      transfer_id   INTEGER NOT NULL REFERENCES stock_transfers(id),
      kind          TEXT NOT NULL DEFAULT 'RECEIVED',
      location_id   INTEGER NOT NULL REFERENCES stock_locations(id),
      received_at   INTEGER NOT NULL,
      user_name     TEXT,
      note          TEXT
    )''',
    '''
    CREATE TABLE transfer_receipt_items (
      id                   INTEGER PRIMARY KEY AUTOINCREMENT,
      receipt_id           INTEGER NOT NULL REFERENCES transfer_receipts(id)
                           ON DELETE CASCADE,
      transfer_item_id     INTEGER REFERENCES stock_transfer_items(id),
      product_id           INTEGER REFERENCES products(id) ON DELETE SET NULL,
      sort_order           INTEGER NOT NULL DEFAULT 0,
      product_name         TEXT NOT NULL,
      base_qty_thousandths INTEGER NOT NULL CHECK (base_qty_thousandths >= 0),
      base_unit_name       TEXT
    )''',
    // ---- Purchases and what we owe (2.0b) ----------------------------------
    '''
    CREATE TABLE purchases (
      id                INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_no       INTEGER NOT NULL UNIQUE,
      series_no         INTEGER,
      series_prefix     TEXT,
      supplier_id       INTEGER NOT NULL REFERENCES suppliers(id),
      supplier_name     TEXT,
      supplier_doc_no   TEXT,
      supplier_doc_at   INTEGER,
      location_id       INTEGER NOT NULL REFERENCES stock_locations(id),
      purchased_at      INTEGER NOT NULL,
      currency_code     TEXT NOT NULL,
      base_currency_code TEXT NOT NULL,
      rate_num          INTEGER NOT NULL CHECK (rate_num > 0),
      rate_den          INTEGER NOT NULL CHECK (rate_den > 0),
      subtotal_minor    INTEGER NOT NULL DEFAULT 0,
      discount_minor    INTEGER NOT NULL DEFAULT 0,
      transport_minor   INTEGER NOT NULL DEFAULT 0,
      tax_minor         INTEGER NOT NULL DEFAULT 0,
      tax_in_cost       INTEGER NOT NULL DEFAULT 1,
      total_minor       INTEGER NOT NULL DEFAULT 0,
      total_base_minor  INTEGER NOT NULL DEFAULT 0,
      paid_minor        INTEGER NOT NULL DEFAULT 0,
      due_at            INTEGER,
      prices_missing    INTEGER NOT NULL DEFAULT 0,
      corrects_id       INTEGER REFERENCES purchases(id),
      user_name         TEXT,
      note              TEXT,
      voided_at         INTEGER,
      void_reason       TEXT,
      voided_by_user_id INTEGER
    )''',
    '''
    CREATE TABLE purchase_items (
      id                         INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id                INTEGER NOT NULL REFERENCES purchases(id)
                                 ON DELETE CASCADE,
      product_id                 INTEGER REFERENCES products(id)
                                 ON DELETE SET NULL,
      package_id                 INTEGER REFERENCES product_packages(id)
                                 ON DELETE SET NULL,
      sort_order                 INTEGER NOT NULL DEFAULT 0,
      product_name               TEXT NOT NULL,
      product_code               TEXT,
      kind                       TEXT NOT NULL DEFAULT 'GOODS',
      unit_name                  TEXT,
      qty_thousandths            INTEGER NOT NULL DEFAULT 0,
      free_qty_thousandths       INTEGER NOT NULL DEFAULT 0,
      package_factor_thousandths INTEGER,
      base_qty_thousandths       INTEGER NOT NULL DEFAULT 0,
      base_unit_name             TEXT,
      unit_price_minor           INTEGER,
      line_discount_minor        INTEGER NOT NULL DEFAULT 0,
      line_total_minor           INTEGER,
      tax_rate_bp                INTEGER,
      cost_total_minor           INTEGER,
      expires_at                 INTEGER
    )''',
    '''
    CREATE TABLE purchase_returns (
      id                 INTEGER PRIMARY KEY AUTOINCREMENT,
      return_no          INTEGER NOT NULL UNIQUE,
      series_no          INTEGER,
      series_prefix      TEXT,
      purchase_id        INTEGER REFERENCES purchases(id),
      supplier_id        INTEGER NOT NULL REFERENCES suppliers(id),
      supplier_name      TEXT,
      location_id        INTEGER NOT NULL REFERENCES stock_locations(id),
      returned_at        INTEGER NOT NULL,
      currency_code      TEXT NOT NULL,
      base_currency_code TEXT NOT NULL,
      rate_num           INTEGER NOT NULL CHECK (rate_num > 0),
      rate_den           INTEGER NOT NULL CHECK (rate_den > 0),
      total_minor        INTEGER NOT NULL DEFAULT 0,
      total_base_minor   INTEGER NOT NULL DEFAULT 0,
      refund_method      TEXT,
      cash_minor         INTEGER NOT NULL DEFAULT 0,
      reason             TEXT,
      user_name          TEXT,
      note               TEXT
    )''',
    '''
    CREATE TABLE purchase_return_items (
      id                         INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_return_id         INTEGER NOT NULL
                                 REFERENCES purchase_returns(id)
                                 ON DELETE CASCADE,
      purchase_item_id           INTEGER REFERENCES purchase_items(id),
      product_id                 INTEGER REFERENCES products(id)
                                 ON DELETE SET NULL,
      sort_order                 INTEGER NOT NULL DEFAULT 0,
      product_name               TEXT NOT NULL,
      unit_name                  TEXT,
      qty_thousandths            INTEGER NOT NULL,
      package_factor_thousandths INTEGER,
      base_qty_thousandths       INTEGER NOT NULL,
      base_unit_name             TEXT,
      total_minor                INTEGER
    )''',
    // What we owe, per currency. `amount_minor` in `currency_code` is what
    // the debt changes by; `paid_minor` in `paid_currency_code` what left
    // the drawer, when that was another currency.
    '''
    CREATE TABLE supplier_transactions (
      id                 INTEGER PRIMARY KEY AUTOINCREMENT,
      supplier_id        INTEGER NOT NULL REFERENCES suppliers(id),
      type               TEXT NOT NULL,
      direction          INTEGER NOT NULL CHECK (direction IN (-1, 1)),
      amount_minor       INTEGER NOT NULL CHECK (amount_minor > 0),
      currency_code      TEXT NOT NULL,
      dated_at           INTEGER NOT NULL,
      payment_method     TEXT,
      from_drawer        INTEGER NOT NULL DEFAULT 0,
      paid_minor         INTEGER,
      paid_currency_code TEXT,
      amount_base_minor  INTEGER,
      receipt_no         INTEGER,
      series_no          INTEGER,
      series_prefix      TEXT,
      doc_no             TEXT,
      purchase_id        INTEGER REFERENCES purchases(id),
      purchase_return_id INTEGER REFERENCES purchase_returns(id),
      reverses_id        INTEGER REFERENCES supplier_transactions(id),
      shift_id           INTEGER REFERENCES shifts(id),
      due_at             INTEGER,
      user_name          TEXT,
      note               TEXT
    )''',
    // ---- THE LEDGER ---------------------------------------------------------
    '''
    CREATE TABLE stock_movements (
      id                      INTEGER PRIMARY KEY AUTOINCREMENT,
      type                    TEXT NOT NULL,
      moved_at                INTEGER NOT NULL,
      location_id             INTEGER REFERENCES stock_locations(id),
      product_id              INTEGER REFERENCES products(id)
                              ON DELETE SET NULL,
      qty_thousandths         INTEGER NOT NULL DEFAULT 0,
      base_unit_name          TEXT,
      counted_thousandths     INTEGER CHECK (counted_thousandths IS NULL
                                             OR counted_thousandths >= 0),
      unit_cost_e6            INTEGER,
      cost_currency_code      TEXT,
      value_base_minor        INTEGER,
      reason                  TEXT,
      note                    TEXT,
      doc_no                  TEXT,
      invoice_id              INTEGER REFERENCES invoices(id)
                              ON DELETE SET NULL,
      return_id               INTEGER REFERENCES invoice_returns(id)
                              ON DELETE SET NULL,
      purchase_item_id        INTEGER REFERENCES purchase_items(id),
      purchase_return_item_id INTEGER REFERENCES purchase_return_items(id),
      transfer_item_id        INTEGER REFERENCES stock_transfer_items(id),
      receipt_item_id         INTEGER REFERENCES transfer_receipt_items(id),
      stocktake_id            INTEGER REFERENCES stocktakes(id),
      reverses_id             INTEGER REFERENCES stock_movements(id)
    )''',
  ];

  /// This device's own: what the movements add up to, and the work that is
  /// not stock yet (a delivery being typed in).
  static const List<String> _localTables = [
    '''
    CREATE TABLE stock_levels (
      product_id      INTEGER NOT NULL
                      REFERENCES products(id) ON DELETE CASCADE,
      location_id     INTEGER NOT NULL
                      REFERENCES stock_locations(id) ON DELETE CASCADE,
      qty_thousandths INTEGER NOT NULL DEFAULT 0,
      counted_at      INTEGER,
      last_sale_at    INTEGER,
      PRIMARY KEY (product_id, location_id)
    ) WITHOUT ROWID''',
    '''
    CREATE TABLE stock_costs (
      product_id         INTEGER PRIMARY KEY
                         REFERENCES products(id) ON DELETE CASCADE,
      average_e6         INTEGER,
      cost_currency_code TEXT,
      stale              INTEGER NOT NULL DEFAULT 1
    )''',
    '''
    CREATE TABLE stock_drafts (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      kind       TEXT NOT NULL,
      content    TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''',
  ];

  static const List<String> _columns = [
    // Empty = by kind: goods yes, services no.
    'ALTER TABLE products ADD COLUMN track_stock INTEGER '
        'CHECK (track_stock IS NULL OR track_stock IN (0,1))',
    'ALTER TABLE products ADD COLUMN supplier_id INTEGER '
        'REFERENCES suppliers(id) ON DELETE SET NULL',
    'ALTER TABLE products ADD COLUMN group_id INTEGER '
        'REFERENCES product_groups(id) ON DELETE SET NULL',
    // Where the goods left from; empty = inventory was off.
    'ALTER TABLE invoices ADD COLUMN location_id INTEGER '
        'REFERENCES stock_locations(id)',
    // PER LINE (the owner's decision on Q10): empty = the invoice's. The
    // screens offer one location per invoice; mixing them later needs no
    // schema step.
    'ALTER TABLE invoice_items ADD COLUMN location_id INTEGER '
        'REFERENCES stock_locations(id)',
    // Empty = where the line had been sold from.
    'ALTER TABLE invoice_return_items ADD COLUMN location_id INTEGER '
        'REFERENCES stock_locations(id)',
    // Where a device sells from; empty = the shop.
    'ALTER TABLE devices ADD COLUMN location_id INTEGER '
        'REFERENCES stock_locations(id)',
    'ALTER TABLE voucher_batches ADD COLUMN purchase_item_id INTEGER '
        'REFERENCES purchase_items(id)',
    'ALTER TABLE shift_cash ADD COLUMN suppliers_minor INTEGER',
  ];

  static const List<String> _indexes = [
    // THE INDEX THE LISTS LIVE ON: every sum, the history, "not sold for 60
    // days" and the averages are answered from it alone. (Measured with
    // another column order: ten seconds instead of one.)
    'CREATE INDEX idx_stock_movements_product ON stock_movements'
        '(product_id, moved_at, location_id, type, qty_thousandths)',
    // Deleting an invoice looks for its movements. Without these it reads
    // the whole ledger for every invoice.
    'CREATE INDEX idx_stock_movements_invoice ON stock_movements(invoice_id) '
        'WHERE invoice_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_return ON stock_movements(return_id) '
        'WHERE return_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_reverses '
        'ON stock_movements(reverses_id) WHERE reverses_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_purchase '
        'ON stock_movements(purchase_item_id) '
        'WHERE purchase_item_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_stocktake '
        'ON stock_movements(stocktake_id) WHERE stocktake_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_purchase_return '
        'ON stock_movements(purchase_return_item_id) '
        'WHERE purchase_return_item_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_transfer '
        'ON stock_movements(transfer_item_id) '
        'WHERE transfer_item_id IS NOT NULL',
    'CREATE INDEX idx_stock_movements_receipt '
        'ON stock_movements(receipt_item_id) '
        'WHERE receipt_item_id IS NOT NULL',
    'CREATE INDEX idx_stock_levels_location '
        'ON stock_levels(location_id, qty_thousandths)',
    'CREATE INDEX idx_stock_rules_location ON stock_rules(location_id)',
    'CREATE INDEX idx_suppliers_name_norm ON suppliers(name_norm)',
    'CREATE INDEX idx_products_group ON products(group_id) '
        'WHERE group_id IS NOT NULL',
    'CREATE INDEX idx_products_supplier ON products(supplier_id) '
        'WHERE supplier_id IS NOT NULL',
    'CREATE INDEX idx_stocktake_lines ON stocktake_lines'
        '(stocktake_id, product_id)',
    'CREATE INDEX idx_stocktake_lines_product ON stocktake_lines(product_id) '
        'WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_transfer_items ON stock_transfer_items(transfer_id)',
    'CREATE INDEX idx_transfer_items_product '
        'ON stock_transfer_items(product_id) WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_transfer_receipts ON transfer_receipts(transfer_id)',
    'CREATE INDEX idx_transfer_receipt_items '
        'ON transfer_receipt_items(receipt_id)',
    'CREATE INDEX idx_transfer_receipt_items_product '
        'ON transfer_receipt_items(product_id) WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_purchases_date ON purchases(purchased_at)',
    'CREATE INDEX idx_purchases_supplier '
        'ON purchases(supplier_id, purchased_at)',
    'CREATE INDEX idx_purchase_items ON purchase_items(purchase_id)',
    'CREATE INDEX idx_purchase_items_product ON purchase_items(product_id) '
        'WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_purchase_items_package ON purchase_items(package_id) '
        'WHERE package_id IS NOT NULL',
    'CREATE INDEX idx_purchase_returns '
        'ON purchase_returns(supplier_id, returned_at)',
    'CREATE INDEX idx_purchase_return_items '
        'ON purchase_return_items(purchase_return_id)',
    'CREATE INDEX idx_purchase_return_items_product '
        'ON purchase_return_items(product_id) WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_supplier_tx '
        'ON supplier_transactions(supplier_id, currency_code, dated_at)',
    'CREATE INDEX idx_supplier_tx_purchase '
        'ON supplier_transactions(purchase_id) WHERE purchase_id IS NOT NULL',
    'CREATE INDEX idx_supplier_tx_shift ON supplier_transactions(shift_id) '
        'WHERE shift_id IS NOT NULL',
    'CREATE UNIQUE INDEX idx_supplier_tx_receipt '
        'ON supplier_transactions(receipt_no) WHERE receipt_no IS NOT NULL',
    'CREATE UNIQUE INDEX idx_supplier_tx_reverses '
        'ON supplier_transactions(reverses_id) WHERE reverses_id IS NOT NULL',
  ];

  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';

  /// A device's own database, and not a backup or a copy being filled.
  static const String _device =
      'EXISTS (SELECT 1 FROM local_state WHERE id = 1)';

  /// What a movement says, and never says otherwise.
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
  ];

  static const List<String> _supplierFrozen = [
    'supplier_id',
    'type',
    'direction',
    'amount_minor',
    'currency_code',
    'dated_at',
    'payment_method',
    'from_drawer',
    'paid_minor',
    'paid_currency_code',
    'amount_base_minor',
    'receipt_no',
    'doc_no',
    'purchase_id',
    'purchase_return_id',
    'reverses_id',
    'due_at',
    'note',
  ];

  static String _same(List<String> columns) =>
      columns.map((c) => 'NEW.$c IS OLD.$c').join(' AND ');

  static const String _identity =
      '(OLD.uuid IS NULL OR NEW.uuid IS OLD.uuid) '
      'AND (OLD.created_by_user_id IS NULL '
      'OR NEW.created_by_user_id IS OLD.created_by_user_id)';

  static final List<String> _guards = [
    // TYPE, SIGN AND LOCATION. An unknown type is refused: a movement this
    // version cannot read must not be added up by it.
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
      WHEN NEW.type IN ('COUNT_FIX', 'MERGE', 'REVERSAL')
        THEN NEW.qty_thousandths != 0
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
    '''
    CREATE TRIGGER trg_stock_movement_no_delete
    BEFORE DELETE ON stock_movements
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'stock movements are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_supplier_tx_frozen
    BEFORE UPDATE ON supplier_transactions
    WHEN $_live AND NOT (${_same(_supplierFrozen)} AND $_identity
      AND (OLD.shift_id IS NULL OR NEW.shift_id IS OLD.shift_id))
    BEGIN
      SELECT RAISE(ABORT, 'ledger entries are never edited');
    END''',
    '''
    CREATE TRIGGER trg_supplier_tx_no_delete
    BEFORE DELETE ON supplier_transactions
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'ledger entries are never deleted');
    END''',
    // A product with movements is switched off, like one that was sold.
    '''
    CREATE TRIGGER trg_product_has_stock BEFORE DELETE ON products
    WHEN $_live
      AND EXISTS (SELECT 1 FROM stock_movements m WHERE m.product_id = OLD.id)
    BEGIN
      SELECT RAISE(ABORT, 'a product with stock movements is never deleted');
    END''',
    '''
    CREATE TRIGGER trg_stock_location_no_delete
    BEFORE DELETE ON stock_locations
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'stock locations are never deleted');
    END''',
  ];

  static const String _counts = "('OPENING', 'COUNT')";
  static const String _costs =
      "('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')";

  /// One row of `stock_levels` there before it is added to. NOT `INSERT OR
  /// IGNORE`: inside a trigger SQLite takes the conflict rule of the
  /// statement that fired it.
  static String _ensure(String row) => '''
      INSERT INTO stock_levels (product_id, location_id)
        SELECT $row.product_id, $row.location_id
        WHERE NOT EXISTS (SELECT 1 FROM stock_levels l
          WHERE l.product_id = $row.product_id
          AND l.location_id = $row.location_id);''';

  static String _add(String row) => '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths + $row.qty_thousandths,
        counted_at = CASE WHEN $row.type IN $_counts
          AND (counted_at IS NULL OR counted_at < $row.moved_at)
          THEN $row.moved_at ELSE counted_at END,
        last_sale_at = CASE WHEN $row.type = 'SALE'
          AND (last_sale_at IS NULL OR last_sale_at < $row.moved_at)
          THEN $row.moved_at ELSE last_sale_at END
      WHERE product_id = $row.product_id AND location_id = $row.location_id;''';

  /// OLD is not there any more (or is another product's now): what it was is
  /// taken off, and the two dates are looked up again.
  static const String _takeOff = '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths - OLD.qty_thousandths,
        counted_at = CASE WHEN OLD.type IN $_counts THEN
          (SELECT MAX(m.moved_at) FROM stock_movements m
           WHERE m.product_id = OLD.product_id
           AND m.location_id = OLD.location_id AND m.type IN $_counts)
          ELSE counted_at END,
        last_sale_at = CASE WHEN OLD.type = 'SALE' THEN
          (SELECT MAX(m.moved_at) FROM stock_movements m
           WHERE m.product_id = OLD.product_id
           AND m.location_id = OLD.location_id AND m.type = 'SALE')
          ELSE last_sale_at END
      WHERE product_id = OLD.product_id AND location_id = OLD.location_id;''';

  static String _stale(String row, String when) => '''
      UPDATE stock_costs SET stale = 1
        WHERE product_id = $row.product_id AND ($when);
      INSERT INTO stock_costs (product_id, stale)
        SELECT $row.product_id, 1 WHERE ($when)
        AND $row.product_id IS NOT NULL
        AND NOT EXISTS (SELECT 1 FROM stock_costs c
          WHERE c.product_id = $row.product_id);''';

  /// The average needs working out again when something that has a cost
  /// moved — or when anything moved BEFORE the newest of those (a late sale:
  /// how much was in stock at the purchase is another number now).
  static String _costMoved(String row) => '$row.type IN $_costs OR EXISTS '
      '(SELECT 1 FROM stock_movements m WHERE m.product_id = $row.product_id '
      'AND m.moved_at >= $row.moved_at AND m.type IN $_costs)';

  /// What [_levels] reads. An update of anything else (the sync's own insert
  /// trigger numbers the row it has just made) changes no sum.
  static const List<String> _moved = [
    'type',
    'moved_at',
    'location_id',
    'product_id',
    'qty_thousandths',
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
    CREATE TRIGGER trg_stock_costs_ai AFTER INSERT ON stock_movements
    WHEN $_device AND NEW.product_id IS NOT NULL
      AND (${_costMoved('NEW')})
    BEGIN
${_stale('NEW', '1')}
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
    CREATE TRIGGER trg_stock_costs_au AFTER UPDATE ON stock_movements
    WHEN $_device
      AND NOT (${_same([..._moved, 'unit_cost_e6', 'cost_currency_code'])})
    BEGIN
      UPDATE stock_costs SET stale = 1
        WHERE product_id = OLD.product_id OR product_id = NEW.product_id;
${_stale('NEW', _costMoved('NEW'))}
    END''',
    '''
    CREATE TRIGGER trg_stock_levels_ad AFTER DELETE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
      AND OLD.location_id IS NOT NULL
    BEGIN
$_takeOff
    END''',
    '''
    CREATE TRIGGER trg_stock_costs_ad AFTER DELETE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
    BEGIN
      UPDATE stock_costs SET stale = 1 WHERE product_id = OLD.product_id;
    END''',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final statement in [..._tables, ..._columns, ..._localTables]) {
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
