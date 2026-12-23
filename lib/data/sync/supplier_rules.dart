import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/purchase_repository.dart';
import '../repositories/supplier_merge_repository.dart';
import '../../core/format/document_number.dart';
import 'review_list.dart';
import 'sync_spec.dart';

/// PURCHASES AND SUPPLIERS ACROSS DEVICES (app 2.0.1,
/// docs/inventory-design.md §9.3) — what the main device asks its owner once
/// a batch of a device is in. Nothing is put together or taken away by
/// itself: the shop may well have bought the same thing twice.
///
/// 1. THE SAME DELIVERY TWICE: a purchase that is new here, from the same
///    supplier and with the same number on the supplier's paper as one that
///    was here. "It is one delivery" voids the newcomer.
/// 2. THE SAME SUPPLIER TWICE: a new supplier with the phone, or the name, of
///    one that was here. "It is one" merges the newcomer into it (app 2.0.5,
///    `SupplierMergeRepository`).
abstract final class SupplierRules {
  static Future<void> afterBatch(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    // What was written on a supplier that was merged away goes on first.
    await SupplierMergeRepository.absorbLate(txn, rows);
    for (final row in rows) {
      if (row.deleted || row.cols != WireRow.allColumns) continue;
      if (row.table == 'purchases') await _delivery(txn, device, row);
      if (row.table == 'suppliers') await _supplier(txn, device, row);
    }
    await _forcedVoids(txn, rows);
  }

  /// 3. WHAT ARRIVES OF A PURCHASE THE OWNER VOIDED WITHOUT WAITING FOR IT
  ///    (app 2.0.4) is taken back as well.
  static Future<void> _forcedVoids(
    Transaction txn,
    Iterable<WireRow> rows,
  ) async {
    final purchases = <String>{};
    final lines = <String>{};
    for (final row in rows) {
      if (row.deleted) continue;
      switch (row.table) {
        case 'purchases':
          purchases.add(row.uuidHex);
        case 'purchase_items' || 'supplier_transactions' || 'purchase_returns':
          if (row.parents['purchase_id'] case final String id) {
            purchases.add(id);
          }
        case 'stock_movements':
          if (row.parents['purchase_item_id'] case final String id) {
            lines.add(id);
          }
      }
    }
    for (final line in lines) {
      final found = await txn.rawQuery(
        'SELECT p.uuid FROM purchase_items t '
        'JOIN purchases p ON p.id = t.purchase_id WHERE t.uuid = ? LIMIT 1',
        [SyncSchema.uuidFromText(line)],
      );
      if (found.isNotEmpty) {
        purchases.add(SyncSchema.uuidText(found.first['uuid']));
      }
    }
    await PurchaseRepository.finishForcedVoids(txn, purchases);
  }

  static String _number(Map<String, Object?> purchase) {
    final number = purchase['purchase_no']! as int;
    return documentFileNumber(
      seriesNumberOf(number),
      shownPrefixOf(purchase['series_prefix'] as String?, number),
    );
  }

  static Future<void> _delivery(Transaction txn, int device, WireRow row) async {
    final found = await txn.rawQuery(
      'SELECT n.id, n.purchase_no, n.series_prefix, n.supplier_name, '
      'n.total_minor, n.currency_code, n.supplier_doc_no, '
      'o.id AS other_id, o.uuid AS other_uuid, o.purchase_no AS other_no, '
      'o.series_prefix AS other_prefix '
      'FROM purchases n JOIN suppliers s ON s.id = n.supplier_id '
      'JOIN purchases o ON o.supplier_id = n.supplier_id '
      'AND o.supplier_doc_no = n.supplier_doc_no AND o.id != n.id '
      'WHERE n.uuid = ? AND n.voided_at IS NULL AND o.voided_at IS NULL '
      "AND s.is_cash = 0 AND n.supplier_doc_no != '' "
      // (Two of one device's own: whoever typed the second was told.)
      'AND o.purchase_no / ${SyncSchema.numberSpan} != '
      'n.purchase_no / ${SyncSchema.numberSpan} '
      'ORDER BY o.id LIMIT 1',
      [row.uuid],
    );
    if (found.isEmpty) return;
    final purchase = found.first;
    final otherHex = SyncSchema.uuidText(purchase['other_uuid']);
    if (await _asked(
      txn,
      AuditAction.syncSameDelivery,
      'purchase',
      row.uuidHex,
      otherHex,
      [purchase['id']! as int, purchase['other_id']! as int],
    )) {
      return;
    }
    final line = await AuditRepository(txn).log(
      AuditAction.syncSameDelivery,
      entityType: 'purchase',
      entityId: purchase['id'] as int?,
      details: {
        'row': row.uuidHex,
        'other': otherHex,
        'doc': _number(purchase),
        'other_doc': _number({
          'purchase_no': purchase['other_no'],
          'series_prefix': purchase['other_prefix'],
        }),
        'supplier': purchase['supplier_name'],
        'supplier_doc': purchase['supplier_doc_no'],
        'cash_amount': purchase['total_minor'],
        'currency': purchase['currency_code'],
        'device': device,
        'device_name': await _deviceName(txn, device),
      },
    );
    await ReviewList.open(txn, line);
  }

  static Future<void> _supplier(Transaction txn, int device, WireRow row) async {
    final found = await txn.rawQuery(
      'SELECT n.id, n.name, n.phone, o.id AS other_id, o.uuid AS other_uuid, '
      'o.name AS other_name FROM suppliers n JOIN suppliers o ON o.id != n.id '
      'AND o.is_active = 1 AND o.is_cash = 0 '
      "AND ((COALESCE(n.phone_norm, '') != '' AND o.phone_norm = n.phone_norm) "
      'OR (o.name_norm = n.name_norm '
      "AND (COALESCE(n.phone_norm, '') = '' OR COALESCE(o.phone_norm, '') = ''))) "
      'WHERE n.uuid = ? AND n.is_active = 1 AND n.is_cash = 0 '
      'ORDER BY o.id LIMIT 1',
      [row.uuid],
    );
    if (found.isEmpty) return;
    final supplier = found.first;
    final otherHex = SyncSchema.uuidText(supplier['other_uuid']);
    if (await _asked(
      txn,
      AuditAction.syncSameSupplier,
      'supplier',
      row.uuidHex,
      otherHex,
      [supplier['id']! as int, supplier['other_id']! as int],
    )) {
      return;
    }
    final line = await AuditRepository(txn).log(
      AuditAction.syncSameSupplier,
      entityType: 'supplier',
      entityId: supplier['id'] as int?,
      details: {
        'row': row.uuidHex,
        'other': otherHex,
        'supplier': supplier['name'],
        'other_name': supplier['other_name'],
        'phone': supplier['phone'],
        'device': device,
        'device_name': await _deviceName(txn, device),
      },
    );
    await ReviewList.open(txn, line);
  }

  static Future<String?> _deviceName(DatabaseExecutor db, int device) async {
    final rows = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [device],
      limit: 1,
    );
    final name = rows.isEmpty ? null : rows.first['name'] as String?;
    return name == null || name.isEmpty ? null : name;
  }

  /// A question is asked once, whatever the answer was.
  static Future<bool> _asked(
    DatabaseExecutor db,
    AuditAction action,
    String entity,
    String a,
    String b,
    List<int> ids,
  ) async {
    for (final line in await db.rawQuery(
      'SELECT details FROM audit_log WHERE action = ? '
      'AND entity_type = ? AND entity_id IN (?, ?)',
      [action.db, entity, ...ids],
    )) {
      final text = line['details'] as String?;
      if (text == null) continue;
      final details = jsonDecode(text) as Map;
      final pair = {details['row'], details['other']};
      if (pair.contains(a) && pair.contains(b)) return true;
    }
    return false;
  }
}
