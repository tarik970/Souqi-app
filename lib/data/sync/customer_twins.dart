import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/customer_merge_repository.dart';
import 'renewal_chain.dart';
import 'review_list.dart';
import 'sync_spec.dart';

/// CUSTOMERS ACROSS DEVICES (app 1.4.3) — what the main device does about
/// customers once a batch of a device is in (`SyncReceiver`, with the
/// triggers on: everything written here is the main device's own change
/// and travels):
/// 1. rows that arrived for a customer that was merged away go to the
///    customer that was kept (`CustomerMergeRepository.absorbLate`);
/// 2. a NEW customer that looks like one that is already here is put on
///    the owner's review list ([findTwins]);
/// 3. an account two devices renewed while apart is settled
///    (`RenewalChain`).
class CustomerRules {
  CustomerRules._();

  /// Returns the accounts (uuid, hex) whose renewal dates the main device
  /// decides — see [RenewalChain.afterBatch].
  static Future<Set<String>> afterBatch(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    await CustomerMergeRepository.absorbLate(txn, rows);
    await findTwins(txn, device, rows);
    return RenewalChain.afterBatch(txn, device, rows);
  }

  /// See [RenewalChain.datesOnly].
  static bool datesOnly(Map<String, Object?> details) =>
      RenewalChain.datesOnly(details);

  /// TWO DEVICES MADE THE SAME CUSTOMER WHILE APART. A customer that is NEW
  /// in this batch and has
  /// - the phone number of another active customer (`phone_norm`, not
  ///   empty), or
  /// - the name of another active customer (`name_norm`) while NEITHER has
  ///   a phone number,
  /// is asked about once ([AuditAction.syncCustomerTwin] on the review
  /// list: `row` = the newcomer, `other` = the one that was here — the
  /// oldest of them). The owner answers "they are one" (the newcomer is
  /// merged into the one that was here) or "they are two people". Nothing
  /// is merged by itself: two people do share a name.
  ///
  /// Two customers a device made itself in the same batch are not asked
  /// about — whoever typed them saw both.
  static Future<void> findTwins(
    Transaction txn,
    int device,
    Iterable<WireRow> rows,
  ) async {
    final born = [
      for (final row in rows)
        if (row.table == 'customers' &&
            !row.deleted &&
            row.cols == WireRow.allColumns)
          row,
    ];
    if (born.isEmpty) return;
    final together = {for (final row in born) row.uuidHex};
    String? deviceName;
    var named = false;
    for (final row in born) {
      final found = await txn.query(
        'customers',
        columns: ['id', 'name', 'name_norm', 'phone', 'phone_norm', 'is_active'],
        where: 'uuid = ?',
        whereArgs: [row.uuid],
        limit: 1,
      );
      if (found.isEmpty || found.first['is_active'] == 0) continue;
      final customer = found.first;
      final phone = (customer['phone_norm'] as String?) ?? '';
      final others = phone.isNotEmpty
          ? await txn.query(
              'customers',
              columns: ['id', 'uuid', 'name'],
              where: 'phone_norm = ? AND id != ? AND is_active = 1',
              whereArgs: [phone, customer['id']],
              orderBy: 'created_at ASC, uuid ASC',
            )
          : await txn.query(
              'customers',
              columns: ['id', 'uuid', 'name'],
              where: 'name_norm = ? AND id != ? AND is_active = 1 '
                  "AND (phone_norm IS NULL OR phone_norm = '')",
              whereArgs: [customer['name_norm'], customer['id']],
              orderBy: 'created_at ASC, uuid ASC',
            );
      Map<String, Object?>? other;
      for (final candidate in others) {
        if (together.contains(SyncSchema.uuidText(candidate['uuid']))) continue;
        other = candidate;
        break;
      }
      if (other == null) continue;
      final otherHex = SyncSchema.uuidText(other['uuid']);
      if (await _asked(txn, row.uuidHex, otherHex, [
        customer['id']! as int,
        other['id']! as int,
      ])) {
        continue;
      }
      if (!named) {
        named = true;
        final devices = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ?',
          whereArgs: [device],
          limit: 1,
        );
        final name = devices.isEmpty ? null : devices.first['name'] as String?;
        deviceName = name == null || name.isEmpty ? null : name;
      }
      final line = await AuditRepository(txn).log(
        AuditAction.syncCustomerTwin,
        entityType: 'customer',
        entityId: customer['id'] as int?,
        details: {
          'table': 'customers',
          'row': row.uuidHex,
          'other': otherHex,
          'device': device,
          'device_name': deviceName,
          'customer': customer['name'],
          'other_name': other['name'],
          'phone': phone.isEmpty ? null : customer['phone'],
          'by': phone.isEmpty ? 'name' : 'phone',
        },
      );
      await ReviewList.open(txn, line);
    }
  }

  /// Whether the owner was asked about these two before (whatever the
  /// answer was): a question is asked once.
  static Future<bool> _asked(
    Transaction txn,
    String a,
    String b,
    List<int> ids,
  ) async {
    final lines = await txn.rawQuery(
      'SELECT details FROM audit_log WHERE action = ? '
      "AND entity_type = 'customer' AND entity_id IN (?, ?)",
      [AuditAction.syncCustomerTwin.db, ...ids],
    );
    for (final line in lines) {
      final text = line['details'] as String?;
      if (text == null) continue;
      final details = jsonDecode(text) as Map;
      final pair = {details['row'], details['other']};
      if (pair.contains(a) && pair.contains(b)) return true;
    }
    return false;
  }
}
