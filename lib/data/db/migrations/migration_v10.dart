import 'package:sqflite/sqflite.dart';

import 'migration.dart';

/// Schema version 10: WHOLESALE (app version 1.1.0) — price levels, packages
/// and what an A4 document prints.
///
/// NOTHING THAT EXISTS CHANGES. Every product keeps its price exactly where
/// it is: `products.price_minor` IS the price of level 1 ("Retail"), so
/// after this step every product has its level-1 price = its current price
/// and no package. The new tables are empty except for the five level slots;
/// the new columns are NULL on every existing row. A shop that never turns
/// the wholesale features on never reads any of it.
///
/// PRICE LEVELS
/// - `price_levels`: five fixed slots (id 1…5). Level 1 is Retail, always
///   active, and has no rule; "Wholesale" is active; the other three are
///   there to be switched on and renamed. `rule_bp` is the optional fallback
///   of a level, in basis points off the Retail price (−1000 = Retail −10 %),
///   used for a product that has no price of its own at that level.
/// - `product_level_prices`: a product's own price at a level above Retail.
/// - `currencies.price_round_minor`: the step a COMPUTED price (a level's
///   rule, a package priced as base × factor) is rounded to, in minor units
///   of that currency. 1 = no rounding.
/// - `customers.price_level_id`: the level a customer buys at;
///   `customer_prices`: a customer's SPECIAL price for one product (or one
///   package of it — `package_id`, 0 = the base unit).
///
/// PACKAGES
/// - `product_packages`: up to four per GOODS product (the limit is the
///   repository's), each a unit, a factor in base units (thousandths: a
///   carton of 12 is 12000, a 0.5 kg bag is 500), its own barcode and its
///   Retail price — NULL = the base price × the factor.
/// - `package_level_prices`: a package's own price at a level above Retail.
/// - ONE BARCODE, ONE THING TO SELL, across both tables: a UNIQUE partial
///   index on the packages, and four triggers that refuse a barcode the
///   other table already holds.
///
/// WHAT A SALE KEEPS (snapshots, like every other column of an invoice)
/// - `invoices`: the price level (`price_level_id`, `price_level_name`) and
///   the customer's address (`customer_address`, with the new
///   `customers.address`).
/// - `invoice_items`: where the price came from (`price_source`: LEVEL /
///   SPECIAL / MANUAL) and, for a line sold by the package, the package
///   (`package_id`), its factor and the quantity in BASE units with the base
///   unit's name. `unit_name` and `qty_thousandths` stay what was sold — the
///   package's name and the number of packages — so totals, returns and
///   every paper read them as they always did.
/// - `invoice_return_items`: the same three package columns.
/// - `price_changes.level_id` / `price_change_items.package_id`: the bulk
///   price change now says which level it changed, and can change packages.
class MigrationV10 implements Migration {
  const MigrationV10();

  @override
  int get version => 10;

  /// The five level slots: (id, Arabic name, English name, active).
  static const List<(int, String, String, bool)> seedLevels = [
    (1, 'مفرق', 'Retail', true),
    (2, 'جملة', 'Wholesale', true),
    (3, 'نص جملة', 'Half wholesale', false),
    (4, 'موزع', 'Distributor', false),
    (5, 'مستوى 5', 'Level 5', false),
  ];

  static const List<String> _ddl = [
    '''
    CREATE TABLE price_levels (
      id         INTEGER PRIMARY KEY CHECK (id BETWEEN 1 AND 5),
      name_ar    TEXT NOT NULL,
      name_en    TEXT NOT NULL,
      is_active  INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
      sort_order INTEGER NOT NULL DEFAULT 0,
      rule_bp    INTEGER CHECK (rule_bp IS NULL
                                OR (rule_bp BETWEEN -9999 AND 100000)),
      CHECK (id != 1 OR (is_active = 1 AND rule_bp IS NULL))
    )''',
    '''
    CREATE TABLE product_level_prices (
      product_id  INTEGER NOT NULL REFERENCES products(id) ON DELETE CASCADE,
      level_id    INTEGER NOT NULL REFERENCES price_levels(id) ON DELETE CASCADE
                  CHECK (level_id > 1),
      price_minor INTEGER NOT NULL CHECK (price_minor >= 0),
      PRIMARY KEY (product_id, level_id)
    )''',
    '''
    CREATE TABLE product_packages (
      id                 INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id         INTEGER NOT NULL REFERENCES products(id) ON DELETE CASCADE,
      unit_id            INTEGER NOT NULL REFERENCES units(id) ON DELETE RESTRICT,
      factor_thousandths INTEGER NOT NULL CHECK (factor_thousandths > 0),
      barcode            TEXT,
      price_minor        INTEGER CHECK (price_minor IS NULL OR price_minor >= 0),
      round_price        INTEGER NOT NULL DEFAULT 0 CHECK (round_price IN (0,1)),
      sort_order         INTEGER NOT NULL DEFAULT 0,
      created_at         INTEGER NOT NULL,
      UNIQUE (product_id, unit_id)
    )''',
    'CREATE INDEX idx_packages_product '
        'ON product_packages(product_id, sort_order, id)',
    'CREATE UNIQUE INDEX idx_packages_barcode ON product_packages(barcode) '
        'WHERE barcode IS NOT NULL',
    // Deleting a unit looks for the packages named after it (RESTRICT).
    'CREATE INDEX idx_packages_unit ON product_packages(unit_id)',
    '''
    CREATE TABLE package_level_prices (
      package_id  INTEGER NOT NULL
                  REFERENCES product_packages(id) ON DELETE CASCADE,
      level_id    INTEGER NOT NULL REFERENCES price_levels(id) ON DELETE CASCADE
                  CHECK (level_id > 1),
      price_minor INTEGER NOT NULL CHECK (price_minor >= 0),
      PRIMARY KEY (package_id, level_id)
    )''',
    '''
    CREATE TABLE customer_prices (
      customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
      product_id  INTEGER NOT NULL REFERENCES products(id) ON DELETE CASCADE,
      package_id  INTEGER NOT NULL DEFAULT 0,
      price_minor INTEGER NOT NULL CHECK (price_minor >= 0),
      updated_at  INTEGER NOT NULL,
      PRIMARY KEY (customer_id, product_id, package_id)
    )''',
    // Deleting a product looks for its special prices (ON DELETE CASCADE).
    'CREATE INDEX idx_customer_prices_product ON customer_prices(product_id)',
    // A package that goes takes the special prices set for it along
    // (`package_id` is 0 for the base unit, so it cannot be a foreign key).
    '''
    CREATE TRIGGER trg_package_delete_prices
    AFTER DELETE ON product_packages
    BEGIN
      DELETE FROM customer_prices WHERE package_id = OLD.id;
    END''',
    // ONE BARCODE, ONE THING TO SELL: a package never takes a barcode a
    // product carries, nor a product one a package carries.
    '''
    CREATE TRIGGER trg_package_barcode_insert
    BEFORE INSERT ON product_packages
    WHEN NEW.barcode IS NOT NULL
         AND EXISTS (SELECT 1 FROM products WHERE barcode = NEW.barcode)
    BEGIN
      SELECT RAISE(ABORT, 'barcode belongs to a product');
    END''',
    '''
    CREATE TRIGGER trg_package_barcode_update
    BEFORE UPDATE OF barcode ON product_packages
    WHEN NEW.barcode IS NOT NULL
         AND EXISTS (SELECT 1 FROM products WHERE barcode = NEW.barcode)
    BEGIN
      SELECT RAISE(ABORT, 'barcode belongs to a product');
    END''',
    '''
    CREATE TRIGGER trg_product_barcode_insert
    BEFORE INSERT ON products
    WHEN NEW.barcode IS NOT NULL
         AND EXISTS (SELECT 1 FROM product_packages WHERE barcode = NEW.barcode)
    BEGIN
      SELECT RAISE(ABORT, 'barcode belongs to a package');
    END''',
    '''
    CREATE TRIGGER trg_product_barcode_update
    BEFORE UPDATE OF barcode ON products
    WHEN NEW.barcode IS NOT NULL
         AND EXISTS (SELECT 1 FROM product_packages WHERE barcode = NEW.barcode)
    BEGIN
      SELECT RAISE(ABORT, 'barcode belongs to a package');
    END''',
    'ALTER TABLE currencies ADD COLUMN price_round_minor INTEGER NOT NULL '
        'DEFAULT 1 CHECK (price_round_minor > 0)',
    'ALTER TABLE customers ADD COLUMN price_level_id INTEGER '
        'REFERENCES price_levels(id) ON DELETE SET NULL',
    'ALTER TABLE customers ADD COLUMN address TEXT',
    'ALTER TABLE invoices ADD COLUMN price_level_id INTEGER',
    'ALTER TABLE invoices ADD COLUMN price_level_name TEXT',
    'ALTER TABLE invoices ADD COLUMN customer_address TEXT',
    'ALTER TABLE invoice_items ADD COLUMN price_source TEXT '
        "CHECK (price_source IS NULL "
        "OR price_source IN ('LEVEL','SPECIAL','MANUAL'))",
    'ALTER TABLE invoice_items ADD COLUMN package_id INTEGER',
    'ALTER TABLE invoice_items ADD COLUMN package_factor_thousandths INTEGER '
        'CHECK (package_factor_thousandths IS NULL '
        'OR package_factor_thousandths > 0)',
    'ALTER TABLE invoice_items ADD COLUMN base_qty_thousandths INTEGER',
    'ALTER TABLE invoice_items ADD COLUMN base_unit_name TEXT',
    'ALTER TABLE invoice_return_items ADD COLUMN package_factor_thousandths '
        'INTEGER',
    'ALTER TABLE invoice_return_items ADD COLUMN base_qty_thousandths INTEGER',
    'ALTER TABLE invoice_return_items ADD COLUMN base_unit_name TEXT',
    'ALTER TABLE price_changes ADD COLUMN level_id INTEGER NOT NULL DEFAULT 1',
    // The undo record of a bulk change: its key was (change, product); a
    // change can now touch a product's packages too, so the table is made
    // again with the package in the key (0 = the product's own price). It
    // only ever holds the LAST change, and its rows are copied across.
    'ALTER TABLE price_change_items RENAME TO price_change_items_v6',
    'DROP INDEX IF EXISTS idx_price_change_product',
    '''
    CREATE TABLE price_change_items (
      change_id       INTEGER NOT NULL
                      REFERENCES price_changes(id) ON DELETE CASCADE,
      product_id      INTEGER NOT NULL
                      REFERENCES products(id) ON DELETE CASCADE,
      package_id      INTEGER NOT NULL DEFAULT 0,
      currency_code   TEXT NOT NULL,
      old_price_minor INTEGER NOT NULL,
      new_price_minor INTEGER NOT NULL,
      PRIMARY KEY (change_id, product_id, package_id)
    )''',
    'INSERT INTO price_change_items (change_id, product_id, package_id, '
        'currency_code, old_price_minor, new_price_minor) '
        'SELECT change_id, product_id, 0, currency_code, old_price_minor, '
        'new_price_minor FROM price_change_items_v6',
    'DROP TABLE price_change_items_v6',
    'CREATE INDEX idx_price_change_product ON price_change_items(product_id)',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final statement in _ddl) {
      await db.execute(statement);
    }
    for (final (id, nameAr, nameEn, active) in seedLevels) {
      await db.insert('price_levels', {
        'id': id,
        'name_ar': nameAr,
        'name_en': nameEn,
        'is_active': active ? 1 : 0,
        'sort_order': id - 1,
      });
    }
  }
}
