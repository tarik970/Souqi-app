import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/normalize.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/product_group.dart';
import '../../domain/models/voucher.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'stock_ledger.dart';

/// PRODUCT GROUPS (app 2.0.1): made, renamed, switched off — never deleted,
/// so that nothing loses its group by itself — and given to products, one or
/// many at a time.
///
/// They travel like products. THE ID OF A NEW ONE IS CALCULATED from its
/// name: "Drinks" made on two devices while they were apart is one group,
/// and not two.
class ProductGroupRepository {
  ProductGroupRepository(this._db);

  final Database _db;

  /// The groups, by name; [all]: the ones that are switched off too, last.
  Future<List<ProductGroup>> list({bool all = false}) async => [
        for (final row in await _db.rawQuery(
          'SELECT g.*, (SELECT COUNT(*) FROM products p '
          'WHERE p.group_id = g.id AND p.is_active = 1) AS products '
          'FROM product_groups g ${all ? '' : 'WHERE g.is_active = 1 '}'
          'ORDER BY g.is_active DESC, g.name_norm, g.id',
        ))
          ProductGroup.fromMap(row),
      ];

  static Future<Map<String, Object?>?> _named(
    DatabaseExecutor db,
    String norm, {
    int? exceptId,
  }) async {
    final rows = await db.query(
      'product_groups',
      where: 'name_norm = ? AND id <> ?',
      whereArgs: [norm, exceptId ?? 0],
      orderBy: 'is_active DESC, id',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Makes the group [name] and returns its id — the one there is when the
  /// shop has it already (switched on again if it was off).
  Future<int> create(String name) {
    final text = name.trim();
    final norm = normalizeName(text);
    if (norm.isEmpty) throw ArgumentError.value(name, 'name');
    return _db.transaction((txn) => createIn(txn, text));
  }

  /// [create] in the caller's transaction.
  static Future<int> createIn(DatabaseExecutor txn, String text) async {
    final norm = normalizeName(text);
    final there = await _named(txn, norm);
    if (there != null) {
      final id = there['id']! as int;
      if (there['is_active'] == 0) await _setActive(txn, id, true);
      return id;
    }
    final shop = await txn.query(
      'local_state',
      columns: ['shop_id'],
      where: 'id = 1',
    );
    final uuid = StockIds.group(
      shop.isEmpty ? null : shop.first['shop_id'] as Uint8List?,
      norm,
    );
    // Taken by a group that was renamed since: any id will do.
    final taken = await txn.query(
      'product_groups',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [uuid],
    );
    return txn.insert('product_groups', {
      if (taken.isEmpty) 'uuid': uuid,
      'name': text,
      'name_norm': norm,
    });
  }

  /// [ProductGroupTakenException]: another group is called so.
  Future<void> rename(int id, String name) {
    final text = name.trim();
    final norm = normalizeName(text);
    if (norm.isEmpty) throw ArgumentError.value(name, 'name');
    return _db.transaction((txn) async {
      final there = await _named(txn, norm, exceptId: id);
      if (there != null) {
        throw ProductGroupTakenException(there['name']! as String);
      }
      final before = await ActivityLog.row(txn, 'product_groups', id);
      await txn.update(
        'product_groups',
        {'name': text, 'name_norm': norm},
        where: 'id = ?',
        whereArgs: [id],
      );
      await ActivityLog.renamed(
        txn,
        'product_group',
        before?['name'] as String?,
        text,
      );
    });
  }

  static Future<void> _setActive(DatabaseExecutor db, int id, bool active) =>
      db.update(
        'product_groups',
        {'is_active': active ? 1 : 0},
        where: 'id = ?',
        whereArgs: [id],
      );

  Future<void> setActive(int id, {required bool active}) =>
      _setActive(_db, id, active);

  /// Puts [productIds] into [groupId]; null = into none. Returns how many
  /// changed.
  Future<int> assign(Iterable<int> productIds, int? groupId) =>
      _db.transaction((txn) async {
        final now = ShopClock.now().toUtc().millisecondsSinceEpoch;
        final group = await ActivityLog.row(txn, 'product_groups', groupId);
        var changed = 0;
        int? first;
        Object? was;
        for (final id in productIds) {
          if (first == null) {
            final before = await ActivityLog.row(txn, 'products', id);
            was = (await ActivityLog.row(
              txn,
              'product_groups',
              before?['group_id'] as int?,
            ))?['name'];
          }
          final n = await txn.update(
            'products',
            {'group_id': groupId, 'updated_at': now},
            where: 'id = ? AND COALESCE(group_id, 0) <> ?',
            whereArgs: [id, groupId ?? 0],
          );
          if (n > 0) first ??= id;
          changed += n;
        }
        if (changed > 0) {
          // One product: a change of it. Many at once: one line for all.
          await AuditRepository(txn).log(
            AuditAction.productEdit,
            entityType: changed == 1 ? 'product' : null,
            entityId: changed == 1 ? first : null,
            details: {
              if (changed > 1) 'products': changed,
              'changes': {
                'group': [if (changed == 1) was else null, group?['name']],
              },
            },
          );
        }
        return changed;
      });
}
