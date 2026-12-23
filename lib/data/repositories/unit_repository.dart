import 'package:sqflite/sqflite.dart';

import '../../core/utils/normalize.dart';
import '../../domain/models/unit.dart';
import 'activity_log.dart';

/// Thrown when deleting a unit that products still reference.
class UnitInUseException implements Exception {
  const UnitInUseException(this.productCount);

  final int productCount;
}

class UnitRepository {
  UnitRepository(this._db);

  final DatabaseExecutor _db;

  Future<List<Unit>> list({bool includeInactive = false}) async {
    final rows = await _db.query(
      'units',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'is_preset DESC, sort_order ASC, id ASC',
    );
    return rows.map(Unit.fromMap).toList();
  }

  Future<Unit?> getById(int id) async {
    final rows =
        await _db.query('units', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Unit.fromMap(rows.first);
  }

  /// Adds a custom unit. Both localized names get the entered text.
  Future<int> insertCustom(String name) async {
    final next = Sqflite.firstIntValue(await _db.rawQuery(
            'SELECT COALESCE(MAX(sort_order), -1) + 1 FROM units')) ??
        0;
    return _db.insert('units', {
      'name_ar': name.trim(),
      'name_en': name.trim(),
      'is_preset': 0,
      'is_active': 1,
      'sort_order': next,
    });
  }

  /// Makes sure a unit called [nameAr] / [nameEn] exists — the package units
  /// a wholesale shop starts with ("كرتونة / Carton"). Adds a non-preset row
  /// only when no ACTIVE unit has either name already — compared the way
  /// names are compared everywhere ([normalizeName]: "شدة" is "شدّة",
  /// "Carton" is "carton"); returns the unit's id.
  Future<int> ensureUnit(String nameAr, String nameEn) async {
    final ar = nameAr.trim();
    final en = nameEn.trim();
    final wanted = {normalizeName(ar), normalizeName(en)};
    for (final unit in await list()) {
      if (wanted.contains(normalizeName(unit.nameAr)) ||
          wanted.contains(normalizeName(unit.nameEn))) {
        return unit.id!;
      }
    }
    final next = Sqflite.firstIntValue(await _db.rawQuery(
            'SELECT COALESCE(MAX(sort_order), -1) + 1 FROM units')) ??
        0;
    return _db.insert('units', {
      'name_ar': ar,
      'name_en': en,
      'is_preset': 0,
      'is_active': 1,
      'sort_order': next,
    });
  }

  /// Renames a custom unit. Presets cannot be edited.
  Future<void> updateCustom(int id, String name) =>
      ActivityLog.atomic(_db, (db) async {
        final before = await ActivityLog.row(db, 'units', id);
        final changed = await db.update(
          'units',
          {'name_ar': name.trim(), 'name_en': name.trim()},
          where: 'id = ? AND is_preset = 0',
          whereArgs: [id],
        );
        if (changed == 0) return;
        await ActivityLog.renamed(
          db,
          'unit',
          before?['name_ar'] as String?,
          name.trim(),
        );
      });

  Future<int> countProductsUsing(int unitId) async {
    return Sqflite.firstIntValue(await _db.rawQuery(
          // A product's own unit, or the unit one of its packages is
          // named after (schema version 10).
          'SELECT (SELECT COUNT(*) FROM products WHERE unit_id = ?) + '
          '(SELECT COUNT(*) FROM product_packages k WHERE k.unit_id = ? '
          'AND NOT EXISTS (SELECT 1 FROM products p '
          'WHERE p.id = k.product_id AND p.unit_id = ?))',
          [unitId, unitId, unitId],
        )) ??
        0;
  }

  /// Deletes a custom unit. Throws [UnitInUseException] when any product
  /// (active or not) still uses it; presets are never deleted.
  Future<void> deleteCustom(int id) async {
    final used = await countProductsUsing(id);
    if (used > 0) {
      throw UnitInUseException(used);
    }
    await ActivityLog.atomic(_db, (db) async {
      final before = await ActivityLog.row(db, 'units', id);
      final gone = await db.delete('units',
          where: 'id = ? AND is_preset = 0', whereArgs: [id]);
      if (gone > 0) {
        await ActivityLog.removed(db, 'unit', '${before?['name_ar'] ?? ''}');
      }
    });
  }
}
