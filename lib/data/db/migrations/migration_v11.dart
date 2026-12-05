import 'package:sqflite/sqflite.dart';

import '../../../core/utils/normalize.dart';
import 'migration.dart';

/// Schema version 11: TURKISH (app version 1.1.1) — the two things a
/// language and a tax display cannot do without a column.
///
/// NOTHING THAT EXISTS CHANGES for a shop that never types a Turkish letter
/// and never turns the tax on: the new columns are NULL / 0 on every
/// existing row, and no stored name is touched.
///
/// TAX (KDV / VAT) — off by default, see lib/domain/models/tax.dart
/// - `products.tax_rate_bp`: a product's own rate in basis points
///   (2000 = 20 %); NULL = the shop's default rate.
/// - `invoice_items.tax_rate_bp`: the rate a line was sold at — a snapshot,
///   like its price. NULL on a sale made with the tax off.
/// - `invoices.tax_mode`: NULL (no tax), INCLUDED (the prices held the tax)
///   or EXCLUDED (the tax was added on top — `total_minor` is then
///   subtotal − discount + `tax_minor`).
/// - `invoices.tax_minor`: the tax in the invoice currency;
///   `invoices.tax_base_minor`: the same share of `total_base_minor`, for
///   the statistics; `invoices.tax_breakdown`: the per-rate groups as they
///   were printed, `[[rate_bp, base_minor, tax_minor], …]` — a snapshot, so
///   a copy printed next year shows the same numbers whatever the settings
///   say by then.
/// - `invoice_returns.tax_base_minor`: the part of a return's
///   `refund_base_minor` that is tax, so "sales excluding tax" stays right
///   after a return.
///
/// TURKISH LETTERS IN SEARCH
/// `normalizeName` now reads İ / I / ı / i as one letter and ş ç ğ ö ü
/// (â î û) as s c g o u (a i u), so "IŞIK" finds "ışık" and "sut" finds
/// "süt". A name saved before this step that holds one of those letters has
/// an old normalized value; those rows — and only those — get it
/// recomputed, in every table that keeps a normalized name. The names
/// themselves are not touched.
class MigrationV11 implements Migration {
  const MigrationV11();

  @override
  int get version => 11;

  static const List<String> _ddl = [
    'ALTER TABLE products ADD COLUMN tax_rate_bp INTEGER '
        'CHECK (tax_rate_bp IS NULL OR (tax_rate_bp BETWEEN 0 AND 10000))',
    'ALTER TABLE invoice_items ADD COLUMN tax_rate_bp INTEGER',
    'ALTER TABLE invoices ADD COLUMN tax_mode TEXT '
        "CHECK (tax_mode IS NULL OR tax_mode IN ('INCLUDED','EXCLUDED'))",
    'ALTER TABLE invoices ADD COLUMN tax_minor INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE invoices ADD COLUMN tax_base_minor INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE invoices ADD COLUMN tax_breakdown TEXT',
    'ALTER TABLE invoice_returns ADD COLUMN tax_base_minor '
        'INTEGER NOT NULL DEFAULT 0',
  ];

  /// Every (table, name column, normalized column) `normalizeName` fills.
  static const List<(String, String, String)> normalizedNames = [
    ('products', 'name', 'name_norm'),
    ('customers', 'name', 'name_norm'),
    ('invoice_items', 'product_name', 'product_name_norm'),
    ('invoices', 'customer_name', 'customer_name_norm'),
    ('invoice_returns', 'customer_name', 'customer_name_norm'),
    ('invoice_return_items', 'product_name', 'product_name_norm'),
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final statement in _ddl) {
      await db.execute(statement);
    }
    // The letters `normalizeName` folds since 1.1.1 (İ, ı, ş, ç, ğ, ö, ü…
    // in both cases, and the combining marks): the rows whose normalized
    // name can change. `instr` compares bytes, so this finds exactly the
    // names with one of them — in a shop without Turkish names, none.
    final letters = foldedLatinLetters;
    final anyLetter = List.filled(letters.length, 'instr(name, ?) > 0');
    for (final (table, name, norm) in normalizedNames) {
      final rows = await db.rawQuery(
        'SELECT id, name, norm FROM '
        '(SELECT id, $name AS name, $norm AS norm FROM $table '
        'WHERE $name IS NOT NULL) '
        'WHERE ${anyLetter.join(' OR ')}',
        letters,
      );
      for (final row in rows) {
        final normalized = normalizeName(row['name']! as String);
        if (normalized == row['norm']) continue;
        await db.update(
          table,
          {norm: normalized},
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    }
  }
}
