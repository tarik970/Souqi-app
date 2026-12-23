import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/constants/settings_keys.dart';
import '../../repositories/activity_index.dart';
import '../sync_schema.dart';
import 'migration.dart';

/// THE ACTIVITY LOG (app 2.0.4): `audit_log` becomes the shop's record of
/// everything that is done.
///
/// - `customer_id`: the customer a line is about (a sale, a payment…), for
///   the list of one customer. Cleared when the customer's row goes.
/// - `amount_minor`: the amount of the line in the base currency.
/// - `search`: what the line is looked up by (`ActivityIndex.searchText`).
/// - NOBODY EDITS OR DELETES A LINE: two triggers refuse it on every device,
///   whoever is signed in. What still passes: the stamps the database itself
///   puts on a new line, a link that is cleared because the row it pointed at
///   is gone, and — with the triggers paused — the sync and a restore.
/// - The indexes the list reads: 500,000 lines are filtered from
///   `idx_audit_time` alone, without touching the table.
///
/// NO LINE CHANGES FOR THE SYNC: the lines that are there get the new columns
/// while the table has no sync triggers — no new version, nothing in the
/// change log. Every device of the shop works out the same.
class MigrationV16 implements Migration {
  const MigrationV16();

  @override
  int get version => 16;

  /// Lines read and written in one step.
  static const int _page = 500;

  static const List<String> _indexes = [
    'DROP INDEX IF EXISTS idx_audit_created',
    'DROP INDEX IF EXISTS idx_audit_action',
    'DROP INDEX IF EXISTS idx_audit_product',
    'CREATE INDEX idx_audit_time ON audit_log(created_at, action, '
        'created_by_user_id, device_id, amount_minor)',
    'CREATE INDEX idx_audit_action ON audit_log(action, created_at)',
    'CREATE INDEX idx_audit_product ON audit_log(product_id, created_at) '
        'WHERE product_id IS NOT NULL',
    'CREATE INDEX idx_audit_customer ON audit_log(customer_id, created_at) '
        'WHERE customer_id IS NOT NULL',
  ];

  /// Only in a device's live database, and not while the sync or a restore
  /// writes (`SyncSchema`).
  static const String _live =
      '(SELECT paused FROM local_state WHERE id = 1) = 0';

  static const String _fixed = 'NEW.id = OLD.id '
      'AND NEW.created_at IS OLD.created_at '
      'AND NEW.action IS OLD.action '
      'AND NEW.entity_type IS OLD.entity_type '
      'AND NEW.details IS OLD.details '
      'AND NEW.product_name IS OLD.product_name '
      'AND NEW.amount_minor IS OLD.amount_minor '
      'AND NEW.search IS OLD.search '
      'AND (OLD.uuid IS NULL OR NEW.uuid IS OLD.uuid) '
      'AND (OLD.device_id IS NULL OR NEW.device_id IS OLD.device_id) '
      'AND (OLD.row_version IS NULL '
      'OR NEW.created_by_user_id IS OLD.created_by_user_id)';

  /// A link stays what it is, or goes with the row it pointed at.
  static const String _links = '(NEW.product_id IS OLD.product_id '
      'OR (NEW.product_id IS NULL AND NOT EXISTS '
      '(SELECT 1 FROM products p WHERE p.id = OLD.product_id))) '
      'AND (NEW.customer_id IS OLD.customer_id '
      'OR (NEW.customer_id IS NULL AND NOT EXISTS '
      '(SELECT 1 FROM customers c WHERE c.id = OLD.customer_id))) '
      'AND (NEW.entity_id IS OLD.entity_id OR (NEW.entity_id IS NULL '
      "AND OLD.entity_type IN ('product', 'customer', 'batch')))";

  static const List<String> guards = [
    '''
    CREATE TRIGGER trg_audit_frozen
    BEFORE UPDATE ON audit_log
    WHEN $_live AND NOT ($_fixed AND $_links)
    BEGIN
      SELECT RAISE(ABORT, 'the activity log is never edited');
    END''',
    '''
    CREATE TRIGGER trg_audit_no_delete
    BEFORE DELETE ON audit_log
    WHEN $_live
    BEGIN
      SELECT RAISE(ABORT, 'the activity log is never deleted from');
    END''',
  ];

  @override
  Future<void> apply(DatabaseExecutor db) async {
    for (final event in const ['ai', 'au', 'ad']) {
      await db.execute(
        'DROP TRIGGER IF EXISTS ${SyncSchema.triggerName('audit_log', event)}',
      );
    }
    for (final column in const [
      'customer_id INTEGER REFERENCES customers(id) ON DELETE SET NULL',
      'amount_minor INTEGER',
      'search TEXT',
    ]) {
      await db.execute('ALTER TABLE audit_log ADD COLUMN $column');
    }
    await _fill(db);
    await SyncSchema.installTriggers(db, 'audit_log');
    for (final statement in [..._indexes, ...guards]) {
      await db.execute(statement);
    }
  }

  static Future<void> _fill(DatabaseExecutor db) async {
    // Whose account, whose invoice, whose return a line was about.
    for (final sql in const [
      'UPDATE audit_log SET customer_id = (SELECT c.id FROM customers c '
          "WHERE c.id = audit_log.entity_id) WHERE entity_type = 'customer'",
      'UPDATE audit_log SET customer_id = (SELECT d.customer_id '
          'FROM debt_transactions d WHERE d.id = audit_log.entity_id) '
          "WHERE entity_type = 'debt_entry'",
      'UPDATE audit_log SET customer_id = (SELECT i.customer_id '
          'FROM invoices i WHERE i.id = audit_log.entity_id) '
          "WHERE entity_type = 'invoice'",
      'UPDATE audit_log SET customer_id = (SELECT i.customer_id '
          'FROM invoice_returns r JOIN invoices i ON i.id = r.invoice_id '
          "WHERE r.id = audit_log.entity_id) WHERE entity_type = 'return'",
      'UPDATE audit_log SET product_id = entity_id '
          "WHERE entity_type = 'product' AND product_id IS NULL",
    ]) {
      await db.execute(sql);
    }
    final base = (await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.baseCurrencyCode],
    ))
        .map((row) => row['value'] as String?)
        .firstOrNull;
    var after = 0;
    while (true) {
      final rows = await db.query(
        'audit_log',
        columns: ['id', 'details', 'product_name'],
        where: 'id > ?',
        whereArgs: [after],
        orderBy: 'id',
        limit: _page,
      );
      if (rows.isEmpty) return;
      final batch = db.batch();
      for (final row in rows) {
        final details = detailsOf(row['details']);
        final search = ActivityIndex.searchText(
          details,
          product: row['product_name'] as String?,
        );
        final amount = ActivityIndex.amount(details, baseCurrency: base);
        if (search == null && amount == null) continue;
        batch.rawUpdate(
          'UPDATE audit_log SET search = ?, amount_minor = ? WHERE id = ?',
          [search, amount, row['id']],
        );
      }
      await batch.commit(noResult: true);
      after = rows.last['id']! as int;
    }
  }

  /// The facts of a line; none where the text cannot be read.
  static Map<String, Object?> detailsOf(Object? stored) {
    if (stored is! String || stored.isEmpty) return const {};
    try {
      final decoded = jsonDecode(stored);
      if (decoded is Map) {
        return {for (final e in decoded.entries) '${e.key}': e.value};
      }
    } on FormatException {
      // A line written by hand or by an older build.
    }
    return const {};
  }
}
