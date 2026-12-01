import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/utils/barcode.dart';
import 'migration.dart';
import 'migration_v7.dart';

/// Schema version 9: every stored barcode in THE canonical form
/// ([normalizeBarcode], core/utils/barcode.dart).
///
/// Up to version 8 a barcode was stored as read, after `normalizeCode` only
/// (no spaces or dashes, Western digits, upper case). The same packet could
/// therefore be stored as "036000291452" (UPC-A, as one camera read
/// reported it) and looked up as "0036000291452" (EAN-13, the next read)
/// and not be found — the shop was asked for its name again. From now on
/// a UPC-A is stored in its EAN-13 form, a UPC-E expanded, a GTIN-14 with
/// a leading 0 shortened, and control or invisible characters dropped.
///
/// No table changes; `idx_products_barcode` (UNIQUE, from version 7) stays.
///
/// Two products whose barcodes become the same code are handled by the
/// duplicate rule of version 7 ([MigrationV7]): the barcode stays on the
/// product a scan finds — an active product before a deactivated one, then
/// the oldest — and the others lose their barcode only. The clean-up is
/// written to the audit log (`BARCODE_DEDUP`, the same line version 7
/// writes) in the same transaction; a database with no clash gets no line.
class MigrationV9 implements Migration {
  const MigrationV9();

  @override
  int get version => 9;

  static const int _namesLogged = 20;

  @override
  Future<void> apply(DatabaseExecutor db) async {
    final rows = await db.query(
      'products',
      columns: ['id', 'name', 'barcode'],
      where: 'barcode IS NOT NULL',
      // The order a scan resolves a barcode in: the first row of each
      // barcode keeps it.
      orderBy: 'is_active DESC, id ASC',
    );

    final kept = <String>{};
    final clearedNames = <String>[];
    var cleared = 0;
    // id → its new barcode (null = none). Rows not listed keep theirs.
    final changes = <int, String?>{};
    for (final row in rows) {
      final id = row['id'] as int;
      final stored = '${row['barcode']}';
      final canonical = normalizeBarcode(stored);
      if (canonical.isEmpty) {
        changes[id] = null;
      } else if (!kept.add(canonical)) {
        changes[id] = null;
        cleared++;
        if (clearedNames.length < _namesLogged) {
          clearedNames.add('${row['name']}');
        }
      } else if (canonical != stored) {
        changes[id] = canonical;
      }
    }

    // Under the UNIQUE index a row cannot take the value another row still
    // holds, so every changing row is emptied first and the new values are
    // written after — they are all different from each other and from the
    // rows that do not change.
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final id in changes.keys) {
      await db.update(
        'products',
        {'barcode': null},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
    for (final MapEntry(key: id, value: barcode) in changes.entries) {
      if (barcode == null) continue;
      await db.update(
        'products',
        {'barcode': barcode},
        where: 'id = ?',
        whereArgs: [id],
      );
    }

    if (cleared > 0) {
      await db.insert('audit_log', {
        'created_at': now,
        'action': MigrationV7.auditAction,
        'details': jsonEncode({
          'products': cleared,
          'names': clearedNames.join(', '),
        }),
      });
    }
  }
}
