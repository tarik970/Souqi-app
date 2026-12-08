import 'package:sqflite/sqflite.dart';

import '../db/sync_schema.dart';
import 'sync_store.dart';

/// THE RIGHT TO CORRECT A PAPER THE MAIN DEVICE ALREADY HAS (app 1.4.2,
/// docs/sync-design.md §6.3 — the "lease" of a correction).
///
/// A ledger entry is cancelled ONCE. An entry the main device has not seen
/// is its maker's alone and is cancelled there, offline too. For one the
/// main device has, a device first ASKS: the main device says yes when
/// nobody else is at it and the entry is not cancelled already, and from
/// then on tells everybody else "being corrected on Counter 2" — itself
/// included. The device then has the newest state of the entry (it pulls
/// before it goes on) and runs the app's ordinary `DebtRepository.reverse`;
/// the claim ends when the reversal arrives on the main device, when the
/// device lets go of it (the cashier cancelled), at the device's next
/// greeting if it no longer holds it, or when the device is removed. NEVER
/// BY A CLOCK.
///
/// Both sides keep it in their own `sync_state` (`claim:<kind>:<uuid>`):
/// the main device the number of the device that holds it, the device a 1.
///
/// THE ONE GAP THAT IS LEFT, AND HOW IT IS CLOSED. A device sends an entry
/// up, the main device takes it, and the answer is lost: the main device
/// has the entry and its maker still thinks it is its own alone — and would
/// cancel it without asking. So for as long as a device MAY not know that
/// its entries have arrived, nobody else is given them ([unsureMaker]): the
/// main device knows that a device has heard its answers when the device
/// asks for the main device's news, which it does only after everything it
/// sent was answered ([noteSure]). Ledger entries are never changed and
/// never deleted on any device, so two reversals of one entry could not be
/// put right afterwards: they must not happen.
abstract final class CorrectionClaims {
  static const String prefix = 'claim:';

  /// A ledger entry, to be reversed.
  static const String debt = 'debt';

  static String key(String kind, Object? uuid) =>
      '$prefix$kind:${uuid is String ? uuid : SyncSchema.uuidText(uuid)}';

  // ---- The main device -----------------------------------------------------

  /// How much of device N's work the main device knows N knows it has.
  static const String surePrefix = 'sure:';

  /// MAIN DEVICE, when device [deviceNo] asks for its news: by then the
  /// device has heard the answer to everything it has sent so far.
  static Future<void> noteSure(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'sync_peers',
      columns: ['pushed_seq'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final pushed = (rows.first['pushed_seq'] as int?) ?? 0;
    final store = SyncStore(db);
    final key = '$surePrefix$deviceNo';
    if (await store.read(key) != pushed) await store.write(key, pushed);
  }

  /// The device that MADE the ledger entry [entry] (its row here) when it
  /// may still believe the entry is its own alone: something of its work
  /// arrived here and it has not been heard from since. Null = nobody —
  /// also when the maker is the main device, is [asker] itself, or was
  /// removed (a removed device sends nothing any more).
  static Future<int?> unsureMaker(
    DatabaseExecutor db,
    Map<String, Object?> entry, {
    int? asker,
  }) async {
    // Whose a paper is: its number (a device is a range of numbers); an
    // entry without one, the stamp of the device that wrote it.
    final number = entry['receipt_no'] ?? entry['invoice_no'];
    final maker = number is int
        ? number ~/ SyncSchema.numberSpan
        : int.tryParse('${entry['device_id']}');
    if (maker == null || maker == asker) return null;
    final device = await db.query(
      'devices',
      columns: ['is_hub', 'revoked_at'],
      where: 'device_no = ?',
      whereArgs: [maker],
      limit: 1,
    );
    if (device.isEmpty ||
        device.first['is_hub'] == 1 ||
        device.first['revoked_at'] != null) {
      return null;
    }
    final peer = await db.query(
      'sync_peers',
      columns: ['pushed_seq'],
      where: 'device_no = ?',
      whereArgs: [maker],
      limit: 1,
    );
    final pushed = peer.isEmpty ? 0 : (peer.first['pushed_seq'] as int?) ?? 0;
    final sure = await SyncStore(db).read('$surePrefix$maker');
    return pushed > (sure is int ? sure : 0) ? maker : null;
  }

  static Future<String> _nameOf(DatabaseExecutor db, int deviceNo) async {
    final named = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    return named.isEmpty ? '' : (named.first['name'] as String?) ?? '';
  }

  /// MAIN DEVICE: whether its own owner must leave the entry [uuid] alone
  /// for now — a device is cancelling it, or its maker may still think it
  /// its own.
  static Future<bool> busy(DatabaseExecutor db, Object? uuid) async {
    if (await holder(db, debt, uuid) != null) return true;
    final rows = await db.query(
      'debt_transactions',
      columns: ['receipt_no', 'invoice_no', 'device_id'],
      where: 'uuid = ?',
      whereArgs: [uuid is String ? SyncSchema.uuidFromText(uuid) : uuid],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return await unsureMaker(db, rows.first) != null;
  }

  /// Device [deviceNo] asks to correct [uuidHex]. The answer as it goes
  /// over the wire: `ok` 1, or 0 with `why` — `held` (and `by`, the name
  /// of the device that is at it), `done` (already cancelled), `gone`.
  static Future<Map<String, Object?>> grant(
    Database db,
    int deviceNo,
    String kind,
    String uuidHex,
  ) =>
      db.transaction((txn) async {
        final uuid = SyncSchema.uuidFromText(uuidHex);
        if (kind != debt || uuid == null) return {'ok': 0, 'why': 'unknown'};
        final rows = await txn.rawQuery(
          'SELECT t.id, t.type, t.receipt_no, t.invoice_no, t.device_id, '
          '(SELECT rv.id FROM debt_transactions rv '
          'WHERE rv.reverses_id = t.id) AS reversed_by '
          'FROM debt_transactions t WHERE t.uuid = ? LIMIT 1',
          [uuid],
        );
        if (rows.isEmpty) return {'ok': 0, 'why': 'gone'};
        if (rows.first['reversed_by'] != null) return {'ok': 0, 'why': 'done'};
        final store = SyncStore(txn);
        final holder = await store.read(key(kind, uuidHex));
        if (holder is int && holder != deviceNo) {
          return {'ok': 0, 'why': 'held', 'by': await _nameOf(txn, holder)};
        }
        // Its maker may still think it its own, and be cancelling it.
        final maker = await unsureMaker(txn, rows.first, asker: deviceNo);
        if (maker != null) {
          return {'ok': 0, 'why': 'held', 'by': await _nameOf(txn, maker)};
        }
        await store.write(key(kind, uuidHex), deviceNo);
        return {'ok': 1};
      });

  /// Device [deviceNo] lets go of [uuidHex] (nothing when it is not the
  /// holder).
  static Future<void> release(
    DatabaseExecutor db,
    int deviceNo,
    String kind,
    String uuidHex,
  ) async {
    final store = SyncStore(db);
    if (await store.read(key(kind, uuidHex)) == deviceNo) {
      await store.write(key(kind, uuidHex), null);
    }
  }

  /// At a device's greeting: of the claims the main device holds for it,
  /// only those it still names ([held], as `kind:uuid`) stay.
  static Future<void> keepOnly(
    DatabaseExecutor db,
    int deviceNo,
    Iterable<Object?> held,
  ) async {
    final store = SyncStore(db);
    final named = {for (final item in held) '$prefix$item'};
    for (final MapEntry(:key, :value)
        in (await store.readPrefix(prefix)).entries) {
      if (value == deviceNo && !named.contains(key)) {
        await store.write(key, null);
      }
    }
  }

  /// The device is removed: whatever it was correcting is free again.
  static Future<void> dropAll(DatabaseExecutor db, int deviceNo) =>
      keepOnly(db, deviceNo, const []);

  /// The device that is correcting [uuid] right now; null = nobody.
  static Future<int?> holder(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async {
    final value = await SyncStore(db).read(key(kind, uuid));
    return value is int ? value : null;
  }

  /// The correction of [uuid] has arrived: the claim has done its work.
  static Future<void> done(DatabaseExecutor db, String kind, Object? uuid) =>
      SyncStore(db).write(key(kind, uuid), null);

  // ---- A device ------------------------------------------------------------

  /// This device was told yes.
  static Future<void> take(DatabaseExecutor db, String kind, Object? uuid) =>
      SyncStore(db).write(key(kind, uuid), 1);

  static Future<bool> holds(
    DatabaseExecutor db,
    String kind,
    Object? uuid,
  ) async =>
      await SyncStore(db).read(key(kind, uuid)) != null;

  /// What this device holds, as `kind:uuid` — said in every greeting.
  static Future<List<String>> held(DatabaseExecutor db) async => [
        for (final key in (await SyncStore(db).readPrefix(prefix)).keys)
          key.substring(prefix.length),
      ];

  /// The app starts: no correction is under way, so nothing is held.
  static Future<void> clear(DatabaseExecutor db) =>
      SyncStore(db).deletePrefix(prefix);
}
