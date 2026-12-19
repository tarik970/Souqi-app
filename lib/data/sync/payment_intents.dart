import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'sync_store.dart';

/// TWO DEVICES TAKE THE SAME CUSTOMER'S MONEY AT THE SAME MOMENT (app
/// 1.4.6). Each knew the whole debt and each took all of it; both payments
/// are real money and both stand — nobody had been told that the customer
/// owed nothing any more.
///
/// So a counter that is connected ASKS THE MAIN DEVICE what the customer
/// owes before it saves a payment, and the main device remembers that this
/// much is on its way ("intent"): whoever asks next — another counter, or
/// the main device's own payment form — is told what is left WITHOUT it.
/// The intent goes when the payment arrives (in the same transaction), or
/// by itself after [goodFor] when it never does. It is a hint for the
/// question "the customer owes only X", never a lock: no payment is refused
/// or held up by it, and nothing in the books is worked out from it.
///
/// MAIN DEVICE ONLY, in its own `sync_state`:
/// key `pay:CUSTOMER-UUID:DEVICE`, value `AMOUNT@WHEN` (base minor units,
/// epoch ms).
abstract final class PaymentIntents {
  static const String prefix = 'pay:';

  /// How long an announced payment counts that never arrived.
  static const Duration goodFor = Duration(minutes: 2);

  static String _key(String customer, int device) =>
      '$prefix$customer:$device';

  /// What OTHER devices than [device] (null = the main device asks for
  /// itself) have announced for [customer] (its uuid, as text or bytes) and
  /// has not arrived yet, in base minor units.
  static Future<int> announced(
    DatabaseExecutor db,
    Object? customer, {
    int? device,
    required DateTime now,
  }) async {
    if (customer == null) return 0;
    final uuid = customer is String ? customer : SyncSchema.uuidText(customer);
    final store = SyncStore(db);
    final at = now.toUtc().millisecondsSinceEpoch;
    var sum = 0;
    for (final MapEntry(:key, :value)
        in (await store.readPrefix('$prefix$uuid:')).entries) {
      final parts = '$value'.split('@');
      final amount = int.tryParse(parts.first);
      final said = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (amount == null ||
          said == null ||
          (at - said).abs() > goodFor.inMilliseconds) {
        await store.write(key, null);
        continue;
      }
      if (key == _key(uuid, device ?? -1)) continue;
      sum += amount;
    }
    return sum;
  }

  /// MAIN DEVICE: device [device] is about to take [ask]`.amount` from
  /// [ask]`.customer`. The answer: `owes` — what the customer owes now,
  /// without what other devices have announced (negative: they are in
  /// credit) — and `fits`: the payment is no more than that. It is
  /// remembered when it fits, or when the cashier has already been told and
  /// says yes (`sure`). `ok` 0 with `why` `gone`: no such customer here.
  static Future<Map<String, Object?>> answer(
    Database db,
    int device,
    Map<String, Object?> ask, {
    required DateTime now,
  }) =>
      db.transaction((txn) async {
        final customer = ask['customer'];
        final amount = ask['amount'];
        final uuid =
            customer is String ? SyncSchema.uuidFromText(customer) : null;
        if (uuid == null || amount is! int || amount <= 0) {
          return {'ok': 0, 'why': 'unknown'};
        }
        final rows = await txn.rawQuery(
          'SELECT c.id, (SELECT COALESCE(SUM(t.amount_base_minor * '
          't.direction), 0) FROM debt_transactions t '
          'WHERE t.customer_id = c.id) AS balance '
          'FROM customers c WHERE c.uuid = ? LIMIT 1',
          [uuid],
        );
        if (rows.isEmpty) return {'ok': 0, 'why': 'gone'};
        final text = SyncSchema.uuidText(uuid);
        final owes = ((rows.first['balance'] as int?) ?? 0) -
            await announced(txn, text, device: device, now: now);
        final fits = amount <= (owes > 0 ? owes : 0);
        if (fits || ask['sure'] == 1) {
          await SyncStore(txn).write(
            _key(text, device),
            '$amount@${now.toUtc().millisecondsSinceEpoch}',
          );
        }
        return {'ok': 1, 'owes': owes, 'fits': fits ? 1 : 0};
      });

  /// MAIN DEVICE: a payment of [device] for [customer] has arrived.
  static Future<void> arrived(
    DatabaseExecutor db,
    Object? customer,
    int device,
  ) async {
    if (customer == null) return;
    final uuid = customer is String ? customer : SyncSchema.uuidText(customer);
    await SyncStore(db).write(_key(uuid, device), null);
  }

  /// What the main device's OWN payment must leave out of the balance of
  /// customer [customerId]; 0 on every other device.
  static Future<int> announcedHere(
    DatabaseExecutor db,
    int customerId, {
    required DateTime now,
  }) async {
    if (await SyncRepository(db).role() != DeviceRole.hub) return 0;
    final rows = await db.query(
      'customers',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [customerId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return announced(db, rows.first['uuid'], now: now);
  }
}
