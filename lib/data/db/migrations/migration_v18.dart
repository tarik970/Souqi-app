import 'package:sqflite/sqflite.dart';

import '../sync_schema.dart';
import 'migration.dart';
import 'migration_v17.dart';

/// VANS, THE FIELD COPY AND THE ARCHIVE OF OLD MOVEMENTS (app 2.0.7,
/// docs/inventory-design.md §16, §18.3).
///
/// - `devices.field_copy`: 1 = a distributor's phone. It holds the REDUCED
///   COPY of the shop (`FieldCopy`): no suppliers, no costs, no other
///   place's stock. The main device decides it and sends nothing else.
///   `local_state.field_copy`: what THIS database holds — 1 once everything
///   withheld is gone from it.
/// - `archive_runs.stock_cut`: archiving a year takes the stock movements of
///   its invoices too. NULL = a run of an older version (its movements
///   stay); 0 = begun, the year-end averages are not all written yet; else
///   the end of the period, epoch ms: from then on the movements before that
///   moment are not complete any more, and whoever adds movements up starts
///   there ([cutSql]).
/// - `archived_stock`: what the removed movements added up to, per run,
///   product and place. A LEVEL IS THE MOVEMENTS PLUS THESE ROWS, at every
///   moment: triggers of the same kind as the movements' own keep it.
/// - `archived_costs`: what a product cost on average at [cutSql].
///
/// NOT ONE ROW CHANGES: new columns are empty or 0, nothing is logged.
class MigrationV18 implements Migration {
  const MigrationV18();

  @override
  int get version => 18;

  static const List<String> newTables = ['archived_stock', 'archived_costs'];

  static const List<String> _tables = [
    // `sold_thousandths`: how much of it was sold (and not voided).
    '''
    CREATE TABLE archived_stock (
      id               INTEGER PRIMARY KEY AUTOINCREMENT,
      archive_id       INTEGER NOT NULL
                       REFERENCES archive_runs(id) ON DELETE CASCADE,
      product_id       INTEGER NOT NULL
                       REFERENCES products(id) ON DELETE CASCADE,
      location_id      INTEGER NOT NULL REFERENCES stock_locations(id),
      qty_thousandths  INTEGER NOT NULL DEFAULT 0,
      sold_thousandths INTEGER NOT NULL DEFAULT 0,
      last_sale_at     INTEGER,
      UNIQUE (archive_id, product_id, location_id)
    )''',
    // `made_at`: a cost event from before the cut that was written later
    // than this is not in the average yet (`AverageCosts`).
    '''
    CREATE TABLE archived_costs (
      id                 INTEGER PRIMARY KEY AUTOINCREMENT,
      archive_id         INTEGER NOT NULL
                         REFERENCES archive_runs(id) ON DELETE CASCADE,
      product_id         INTEGER NOT NULL
                         REFERENCES products(id) ON DELETE CASCADE,
      average_e6         INTEGER NOT NULL,
      cost_currency_code TEXT NOT NULL,
      made_at            INTEGER NOT NULL,
      UNIQUE (archive_id, product_id)
    )''',
  ];

  static const List<String> _columns = [
    'ALTER TABLE devices ADD COLUMN field_copy INTEGER NOT NULL DEFAULT 0 '
        'CHECK (field_copy IN (0,1))',
    'ALTER TABLE archive_runs ADD COLUMN stock_cut INTEGER',
    'ALTER TABLE local_state ADD COLUMN field_copy INTEGER NOT NULL DEFAULT 0 '
        'CHECK (field_copy IN (0,1))',
  ];

  static const List<String> _changed = ['devices', 'archive_runs'];

  static const List<String> _indexes = [
    'CREATE INDEX idx_archived_stock_product '
        'ON archived_stock(product_id, location_id)',
    'CREATE INDEX idx_archived_stock_location ON archived_stock(location_id)',
    'CREATE INDEX idx_archived_costs_product ON archived_costs(product_id)',
  ];

  /// The moment (epoch ms) before which the movements of this shop are not
  /// complete any more; 0 = they all are.
  static const String cutSql =
      '(SELECT COALESCE(MAX(ar.stock_cut), 0) FROM archive_runs ar)';

  static const String _device =
      'EXISTS (SELECT 1 FROM local_state WHERE id = 1)';
  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';
  static const String _counts = "('OPENING', 'COUNT')";
  static const String _costs =
      "('PURCHASE', 'PURCHASE_VOID', 'PURCHASE_RETURN', 'COST')";

  static String _countedAt(String row) =>
      '(SELECT MAX(m.moved_at) FROM stock_movements m '
      'WHERE m.product_id = $row.product_id '
      'AND m.location_id = $row.location_id '
      'AND ${MigrationV17.standingCount('m')})';

  /// The newest sale of the product and place of [row], archived or not.
  static String _lastSale(String row) =>
      '(SELECT MAX(x.at) FROM ('
      'SELECT MAX(m.moved_at) AS at FROM stock_movements m '
      'WHERE m.product_id = $row.product_id '
      "AND m.location_id = $row.location_id AND m.type = 'SALE' "
      'UNION ALL SELECT MAX(s.last_sale_at) FROM archived_stock s '
      'WHERE s.product_id = $row.product_id '
      'AND s.location_id = $row.location_id) x)';

  /// (The newest sale is only looked up again when it is the one that went:
  /// an archive takes a hundred thousand others.)
  static final String _takeOff = '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths - OLD.qty_thousandths,
        counted_at = CASE WHEN OLD.type IN $_counts
          OR (OLD.type = 'REVERSAL' AND OLD.reverses_id IS NOT NULL)
          THEN ${_countedAt('OLD')} ELSE counted_at END,
        last_sale_at = CASE WHEN OLD.type = 'SALE'
          AND (last_sale_at IS NULL OR OLD.moved_at >= last_sale_at)
          THEN ${_lastSale('OLD')} ELSE last_sale_at END
      WHERE product_id = OLD.product_id AND location_id = OLD.location_id;''';

  static const List<String> _moved = [
    'type',
    'moved_at',
    'location_id',
    'product_id',
    'qty_thousandths',
    'reverses_id',
  ];

  static const List<String> _summed = [
    'product_id',
    'location_id',
    'qty_thousandths',
    'last_sale_at',
  ];

  static String _same(List<String> columns) =>
      columns.map((c) => 'NEW.$c IS OLD.$c').join(' AND ');

  static const String _addArchived = '''
      INSERT INTO stock_levels (product_id, location_id)
        SELECT NEW.product_id, NEW.location_id
        WHERE NOT EXISTS (SELECT 1 FROM stock_levels l
          WHERE l.product_id = NEW.product_id
          AND l.location_id = NEW.location_id);
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths + NEW.qty_thousandths,
        last_sale_at = CASE WHEN NEW.last_sale_at IS NOT NULL
          AND (last_sale_at IS NULL OR last_sale_at < NEW.last_sale_at)
          THEN NEW.last_sale_at ELSE last_sale_at END
      WHERE product_id = NEW.product_id AND location_id = NEW.location_id;''';

  static final String _takeOffArchived = '''
      UPDATE stock_levels SET
        qty_thousandths = qty_thousandths - OLD.qty_thousandths,
        last_sale_at = CASE WHEN OLD.last_sale_at IS NOT NULL
          AND (last_sale_at IS NULL OR OLD.last_sale_at >= last_sale_at)
          THEN ${_lastSale('OLD')} ELSE last_sale_at END
      WHERE product_id = OLD.product_id AND location_id = OLD.location_id;''';

  static const List<String> _dropped = [
    'trg_stock_levels_out',
    'trg_stock_levels_ad',
    'trg_stock_costs_ad',
    'trg_product_has_stock',
    'trg_shift_cash_no_delete',
    'trg_cash_movement_no_delete',
  ];

  static final List<String> _triggers = [
    // A phone that becomes a distributor's forgets the cash of other
    // devices' drawers (`FieldPhone.forget`); so does the sync on it.
    '''
    CREATE TRIGGER trg_shift_cash_no_delete BEFORE DELETE ON shift_cash
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'shift cash rows are never deleted');
    END''',
    '''
    CREATE TRIGGER trg_cash_movement_no_delete BEFORE DELETE ON cash_movements
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'cash movements are never deleted');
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
    CREATE TRIGGER trg_stock_levels_ad AFTER DELETE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
      AND OLD.location_id IS NOT NULL
    BEGIN
$_takeOff
    END''',
    // What an archive takes changes no average: the average starts at the
    // cut, with what is in stock there.
    '''
    CREATE TRIGGER trg_stock_costs_ad AFTER DELETE ON stock_movements
    WHEN $_device AND OLD.product_id IS NOT NULL
      AND (OLD.type IN $_costs OR OLD.moved_at >= $cutSql)
    BEGIN
      UPDATE stock_costs SET stale = 1 WHERE product_id = OLD.product_id;
    END''',
    '''
    CREATE TRIGGER trg_product_has_stock BEFORE DELETE ON products
    WHEN $_live
      AND (EXISTS (SELECT 1 FROM stock_movements m WHERE m.product_id = OLD.id)
        OR EXISTS (SELECT 1 FROM archived_stock s WHERE s.product_id = OLD.id))
    BEGIN
      SELECT RAISE(ABORT, 'a product with stock movements is never deleted');
    END''',
    '''
    CREATE TRIGGER trg_archived_stock_ai AFTER INSERT ON archived_stock
    WHEN $_device
    BEGIN
$_addArchived
    END''',
    '''
    CREATE TRIGGER trg_archived_stock_au AFTER UPDATE ON archived_stock
    WHEN $_device AND NOT (${_same(_summed)})
    BEGIN
$_takeOffArchived
$_addArchived
    END''',
    '''
    CREATE TRIGGER trg_archived_stock_ad AFTER DELETE ON archived_stock
    WHEN $_device
    BEGIN
$_takeOffArchived
    END''',
    // The averages of a year's end arrived, or the cut they belong to.
    for (final (event, row) in const [
      ('INSERT', 'NEW'),
      ('UPDATE', 'NEW'),
      ('DELETE', 'OLD'),
    ])
      '''
    CREATE TRIGGER trg_archived_costs_${event.toLowerCase()}
    AFTER $event ON archived_costs
    WHEN $_device
    BEGIN
      UPDATE stock_costs SET stale = 1 WHERE product_id = $row.product_id;
    END''',
    '''
    CREATE TRIGGER trg_archive_cut_ai AFTER INSERT ON archive_runs
    WHEN $_device AND NEW.stock_cut > 0
    BEGIN
      UPDATE stock_costs SET stale = 1 WHERE stale = 0;
    END''',
    '''
    CREATE TRIGGER trg_archive_cut_au AFTER UPDATE ON archive_runs
    WHEN $_device AND NEW.stock_cut IS NOT OLD.stock_cut
    BEGIN
      UPDATE stock_costs SET stale = 1 WHERE stale = 0;
    END''',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final trigger in _dropped) {
      await db.execute('DROP TRIGGER IF EXISTS $trigger');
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
    for (final statement in [..._indexes, ..._triggers]) {
      await db.execute(statement);
    }
  }
}
