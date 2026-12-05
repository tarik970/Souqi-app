import 'package:sqflite/sqflite.dart';

import 'migration.dart';

/// Schema version 12: PROFIT & REPORTS (app version 1.2.0) — cost prices and
/// the cost snapshot of a sale, expenses, and the summary rows an archived
/// year leaves behind.
///
/// NOTHING THAT EXISTS CHANGES. Every new column is NULL on every existing
/// row and every new table is empty except for the five expense categories.
/// A shop that never switches the profit reports on, never records an
/// expense and never archives a year reads none of it.
///
/// COST (lib/domain/models/profit.dart)
/// - `products.cost_minor` / `cost_currency_code`: what one BASE unit of the
///   product costs the shop, in any currency. NULL = cost unknown. The
///   currency is the product's COST currency: its packages' costs are in it
///   too.
/// - `product_packages.cost_minor`: what one PACKAGE costs; NULL = the
///   product's cost × the factor.
/// - `invoice_items`: THE COST SNAPSHOT of a line, taken when the sale is
///   saved, like its price —
///     `cost_unit_minor` + `cost_currency_code` + `cost_rate_num/den`: the
///       cost of one unit, its currency and that currency's rate that day;
///     `cost_basis`: what "one unit" is — UNIT (what the line was sold by:
///       the package of a package line), BASE (the product's base unit, for
///       a package without a cost of its own: the cost is then counted on
///       `base_qty_thousandths`) or CODES (prepaid cards: the line's cost is
///       the sum of the batch costs of the cards it handed out, and there is
///       no single unit cost);
///     `cost_base_minor`: THE LINE'S COST in the base currency — cost ×
///       quantity × rate with one rounding. NULL = cost unknown: the line is
///       left out of every profit figure and counted in the coverage;
///     `net_base_minor`: the line's NET REVENUE in the base currency — its
///       total less its share of the invoice discount and without the tax.
///       The lines of an invoice add up to exactly
///       `total_base_minor − tax_base_minor`. NULL on a line saved before
///       this version.
/// - `invoice_return_items.cost_base_minor` / `net_base_minor`: the share of
///   the two that a return takes back (cumulative, so the returns of a line
///   add up to exactly the line).
/// - `cost_changes` / `cost_change_items`: the undo record of the LAST bulk
///   cost change, the twin of `price_changes` / `price_change_items`.
///
/// EXPENSES
/// - `expense_categories`: the five presets (`preset_key`; their name is
///   NULL = "the built-in name in the app's language" until the shop renames
///   one) and the shop's own.
/// - `expenses`: amount + currency + that day's rate + the amount in base,
///   the date it counts on (`spent_at`), a note, whether the money came out
///   of the cash drawer, and — for one recorded from a monthly recurring
///   expense — which one and for which month (`recurring_month`, "2026-12":
///   at most one per month, by a UNIQUE index).
/// - `recurring_expenses`: the monthly templates behind the reminder.
///
/// ARCHIVED YEARS
/// - `archive_runs`: one row per "archive a year": the period, what it
///   exported, the file's name, and `completed_at` (NULL while its invoices
///   are still being removed — the run is then continued, never restarted).
/// - `archived_days`: what the removed invoices and returns came to, per
///   local day — so the statistics, the profit and the year-to-year
///   comparisons still include an archived period. A chunk of invoices is
///   added here and deleted from `invoices` in ONE transaction, so at any
///   moment live rows + these rows are the whole truth, never more.
///   `returns_net_base_minor` is what the day's returns took off the NET
///   SALES WITHOUT TAX of the profit reports (`ProfitRepository
///   .returnNetSql`: the returned lines' own net revenue) — not the same as
///   `returns_base_minor − returns_tax_base_minor`, the tax books' figure,
///   when an invoice with two tax rates comes back in part.
class MigrationV12 implements Migration {
  const MigrationV12();

  @override
  int get version => 12;

  /// The preset expense categories, in their order. Their names are in the
  /// ARB files (`expenseCategoryRent` …), by key.
  static const List<String> presetExpenseCategories = [
    'RENT',
    'ELECTRICITY',
    'SALARIES',
    'TRANSPORT',
    'OTHER',
  ];

  static const List<String> _ddl = [
    // ---- Cost ------------------------------------------------------------
    'ALTER TABLE products ADD COLUMN cost_minor INTEGER '
        'CHECK (cost_minor IS NULL OR cost_minor >= 0)',
    'ALTER TABLE products ADD COLUMN cost_currency_code TEXT',
    'ALTER TABLE product_packages ADD COLUMN cost_minor INTEGER '
        'CHECK (cost_minor IS NULL OR cost_minor >= 0)',
    'ALTER TABLE invoice_items ADD COLUMN cost_unit_minor INTEGER',
    'ALTER TABLE invoice_items ADD COLUMN cost_currency_code TEXT',
    'ALTER TABLE invoice_items ADD COLUMN cost_rate_num INTEGER '
        'CHECK (cost_rate_num IS NULL OR cost_rate_num > 0)',
    'ALTER TABLE invoice_items ADD COLUMN cost_rate_den INTEGER '
        'CHECK (cost_rate_den IS NULL OR cost_rate_den > 0)',
    'ALTER TABLE invoice_items ADD COLUMN cost_basis TEXT '
        "CHECK (cost_basis IS NULL OR cost_basis IN ('UNIT','BASE','CODES'))",
    'ALTER TABLE invoice_items ADD COLUMN cost_base_minor INTEGER',
    'ALTER TABLE invoice_items ADD COLUMN net_base_minor INTEGER',
    'ALTER TABLE invoice_return_items ADD COLUMN cost_base_minor INTEGER',
    'ALTER TABLE invoice_return_items ADD COLUMN net_base_minor INTEGER',
    '''
    CREATE TABLE cost_changes (
      id             INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at     INTEGER NOT NULL,
      percent_bp     INTEGER NOT NULL CHECK (percent_bp != 0),
      rounding_step  INTEGER NOT NULL CHECK (rounding_step > 0),
      scope          TEXT NOT NULL
                     CHECK (scope IN ('ALL', 'CURRENCY', 'SELECTED')),
      scope_currency TEXT,
      product_count  INTEGER NOT NULL CHECK (product_count >= 0),
      undone_at      INTEGER
    )''',
    '''
    CREATE TABLE cost_change_items (
      change_id      INTEGER NOT NULL
                     REFERENCES cost_changes(id) ON DELETE CASCADE,
      product_id     INTEGER NOT NULL
                     REFERENCES products(id) ON DELETE CASCADE,
      package_id     INTEGER NOT NULL DEFAULT 0,
      currency_code  TEXT NOT NULL,
      old_cost_minor INTEGER NOT NULL,
      new_cost_minor INTEGER NOT NULL,
      PRIMARY KEY (change_id, product_id, package_id)
    )''',
    // Deleting a product looks for its lines (ON DELETE CASCADE).
    'CREATE INDEX idx_cost_change_product ON cost_change_items(product_id)',

    // ---- Expenses --------------------------------------------------------
    '''
    CREATE TABLE expense_categories (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      preset_key TEXT UNIQUE,
      name       TEXT,
      is_active  INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      CHECK (preset_key IS NOT NULL OR name IS NOT NULL)
    )''',
    '''
    CREATE TABLE recurring_expenses (
      id            INTEGER PRIMARY KEY AUTOINCREMENT,
      category_id   INTEGER NOT NULL
                    REFERENCES expense_categories(id) ON DELETE RESTRICT,
      amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
      currency_code TEXT NOT NULL,
      note          TEXT,
      from_drawer   INTEGER NOT NULL DEFAULT 0 CHECK (from_drawer IN (0,1)),
      day_of_month  INTEGER NOT NULL CHECK (day_of_month BETWEEN 1 AND 31),
      is_active     INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
      start_month   TEXT NOT NULL,
      created_at    INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_recurring_category ON recurring_expenses(category_id)',
    '''
    CREATE TABLE expenses (
      id                INTEGER PRIMARY KEY AUTOINCREMENT,
      category_id       INTEGER NOT NULL
                        REFERENCES expense_categories(id) ON DELETE RESTRICT,
      amount_minor      INTEGER NOT NULL CHECK (amount_minor > 0),
      currency_code     TEXT NOT NULL,
      rate_num          INTEGER NOT NULL CHECK (rate_num > 0),
      rate_den          INTEGER NOT NULL CHECK (rate_den > 0),
      amount_base_minor INTEGER NOT NULL CHECK (amount_base_minor >= 0),
      spent_at          INTEGER NOT NULL,
      note              TEXT,
      from_drawer       INTEGER NOT NULL DEFAULT 0 CHECK (from_drawer IN (0,1)),
      recurring_id      INTEGER
                        REFERENCES recurring_expenses(id) ON DELETE SET NULL,
      recurring_month   TEXT,
      created_at        INTEGER NOT NULL,
      updated_at        INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_expenses_spent ON expenses(spent_at)',
    'CREATE INDEX idx_expenses_category ON expenses(category_id)',
    // One expense per recurring expense and month; also what deleting a
    // recurring expense looks its expenses up by (ON DELETE SET NULL).
    'CREATE UNIQUE INDEX idx_expenses_recurring '
        'ON expenses(recurring_id, recurring_month) '
        'WHERE recurring_id IS NOT NULL',

    // ---- Archived years --------------------------------------------------
    '''
    CREATE TABLE archive_runs (
      id               INTEGER PRIMARY KEY AUTOINCREMENT,
      created_at       INTEGER NOT NULL,
      range_from       INTEGER NOT NULL,
      range_to         INTEGER NOT NULL CHECK (range_to > range_from),
      label            TEXT NOT NULL,
      invoice_count    INTEGER NOT NULL DEFAULT 0,
      return_count     INTEGER NOT NULL DEFAULT 0,
      total_base_minor INTEGER NOT NULL DEFAULT 0,
      file_name        TEXT NOT NULL,
      completed_at     INTEGER
    )''',
    '''
    CREATE TABLE archived_days (
      archive_id               INTEGER NOT NULL
                               REFERENCES archive_runs(id) ON DELETE CASCADE,
      day_start                INTEGER NOT NULL,
      invoice_count            INTEGER NOT NULL DEFAULT 0,
      total_base_minor         INTEGER NOT NULL DEFAULT 0,
      discount_base_minor      INTEGER NOT NULL DEFAULT 0,
      tax_base_minor           INTEGER NOT NULL DEFAULT 0,
      return_count             INTEGER NOT NULL DEFAULT 0,
      returns_base_minor       INTEGER NOT NULL DEFAULT 0,
      returns_tax_base_minor   INTEGER NOT NULL DEFAULT 0,
      returns_net_base_minor   INTEGER NOT NULL DEFAULT 0,
      covered_net_base_minor   INTEGER NOT NULL DEFAULT 0,
      cogs_base_minor          INTEGER NOT NULL DEFAULT 0,
      returned_net_base_minor  INTEGER NOT NULL DEFAULT 0,
      returned_cogs_base_minor INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (archive_id, day_start)
    )''',
    // The statistics read the archived days of a period.
    'CREATE INDEX idx_archived_days_day ON archived_days(day_start)',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final statement in _ddl) {
      await db.execute(statement);
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (var i = 0; i < presetExpenseCategories.length; i++) {
      await db.insert('expense_categories', {
        'preset_key': presetExpenseCategories[i],
        'sort_order': i,
        'created_at': now,
      });
    }
  }
}
