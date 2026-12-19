import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/security/code_cipher.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/settings_repository.dart';
import 'hub_change.dart' show CardsMovingException, HubChange;
import 'hub_restore.dart';
import 'review_list.dart';
import 'sync_store.dart';

/// What one device holds of the shop's card codes (the Hub's stock screen).
class DeviceCodes {
  const DeviceCodes({
    required this.deviceNo,
    required this.name,
    required this.isHub,
    required this.removed,
    required this.held,
    this.free = 0,
    this.sold = 0,
    this.frozen = 0,
  });

  final int deviceNo;
  final String name;
  final bool isHub;

  /// The device was removed from the shop.
  final bool removed;

  /// The owner took its cards back and it is given none until he says so.
  final bool held;

  /// Unsold codes that are this device's to sell right now.
  final int free;

  /// Codes this device sold (its invoices' numbers say so).
  final int sold;

  /// Unsold codes that were with the device when it was removed: nobody
  /// sells them until the owner decides.
  final int frozen;

  /// Everything it was handed and did not give back.
  int get leased => free + sold + frozen;
}

/// What a device that was removed says it sold before it could upload.
class LateSales {
  const LateSales({this.recorded = 0, this.twice = 0});

  /// Codes the Hub now knows to be sold.
  final int recorded;

  /// Codes that had been sold again meanwhile (released by the owner).
  final int twice;
}

/// Cards of one product the main device could hand to a device by hand
/// (`CodeLeases.handable`).
class HandableCards {
  const HandableCards({
    required this.productId,
    required this.name,
    required this.count,
  });

  final int productId;
  final String name;

  /// How many the main device has to hand over.
  final int count;
}

/// CARD CODES ON SEVERAL DEVICES: LEASED BLOCKS (app 1.4.2,
/// docs/sync-design.md §8).
///
/// THE RULE: a code has exactly one owner at any moment —
/// `voucher_codes.reserved_device_id`, a device's number as text — and only
/// the owner sells it (`VoucherRepository.sellForItem` asks for it, and the
/// database refuses anybody else: `trg_voucher_sold_owner`). OWNERSHIP
/// MOVES IN TWO WAYS ONLY, each written by the owner it moves AWAY from:
/// - the HUB hands codes of its own pool to a device ([topUp]): an ordinary
///   change of the Hub's row, which travels like every other;
/// - a DEVICE gives unsold codes back ([giveBack]): an ordinary change of
///   its own, which the Hub takes because the sender owned them.
/// Never by a clock, and never by the Hub over a device's head — except the
/// owner's own decision about a device that is gone ([releaseFrozen]).
///
/// THE SECRET. Every device holds every code's row, with the Hub's
/// ciphertext, which only the Hub can read. A device that is handed a code
/// asks the Hub for it over the encrypted connection ([secrets]), encrypts
/// it at once with ITS OWN key and keeps that beside its other sync state
/// ([store]; `sync_state`, key `lease:<uuid>`). It sells what it holds a
/// secret for, and nothing else — a sale never asks the network anything.
///
/// A DEVICE THAT IS REMOVED keeps what it holds, on the Hub's books, as
/// FROZEN ([freeze]: owner `x<device>`): nobody sells those until the owner
/// says they are the Hub's again ([releaseFrozen]) — the removed phone may
/// still be selling them. A released code is sold on the Hub itself and is
/// never handed to another device ([releasedPrefix]).
///
/// BY HAND (app 1.4.3): the owner also hands a device a number of cards of
/// one product himself ([handOver]) — on top of the blocks, and when the
/// blocks are switched off.
class CodeLeases {
  CodeLeases(this._db);

  final Database _db;

  /// A device's own ciphertext of a code it was handed, by the code's uuid.
  static const String cipherPrefix = 'lease:';

  /// HUB: device N is given no codes (the owner took them back).
  static const String holdPrefix = 'hold:';

  /// HUB: a code the owner RELEASED from a device that was removed (by the
  /// code's uuid; the value is that device's number). It is the Hub's to
  /// sell and is never handed to another device: if the removed phone sold
  /// it after all, the two sales meet on the Hub — where they are seen —
  /// and not on a third phone that is away.
  static const String releasedPrefix = 'rel:';

  static const String _notReleasedSql = 'NOT EXISTS (SELECT 1 '
      "FROM sync_state rs WHERE rs.key = '$releasedPrefix' "
      '|| lower(hex(voucher_codes.uuid)))';

  static const int defaultSize = 10;
  static const int maxSize = 200;

  /// Whose a code is once its device was removed.
  static String frozenOwner(int deviceNo) => 'x$deviceNo';

  /// The key of a code's own ciphertext, as SQL over the code `c`.
  static const String _keySql = "'$cipherPrefix' || lower(hex(c.uuid))";

  /// THE CIPHERTEXT THIS DEVICE READS a code `c` from: its own, when it was
  /// handed the code; the row's (the Hub's) otherwise.
  static const String cipherSql = 'COALESCE((SELECT ls.value '
      'FROM sync_state ls WHERE ls.key = $_keySql), c.code_cipher)';

  /// Whether this device holds its own ciphertext of the code `c`.
  static const String hasCipherSql =
      'EXISTS (SELECT 1 FROM sync_state ls WHERE ls.key = $_keySql)';

  static String cipherKey(Object? uuid) =>
      '$cipherPrefix${SyncSchema.uuidText(uuid)}';

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  static const String _unexpired = '(expiry_at IS NULL OR expiry_at > ?)';

  static const String _order = 'expiry_at IS NULL, expiry_at, batch_id, id';

  // ---- The setting ---------------------------------------------------------

  /// How many codes of one product a device is handed (0 = none: cards are
  /// sold on the main device only).
  static Future<int> size(DatabaseExecutor db) async {
    final size = await SettingsRepository(db).getInt(
      SettingsKeys.codeLeaseSize,
      fallback: defaultSize,
    );
    return size.clamp(0, maxSize).toInt();
  }

  static Future<({int deviceNo, String role})> _self(
    DatabaseExecutor db,
  ) async {
    final rows = await db.query(
      'local_state',
      columns: ['device_no', 'role'],
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return (deviceNo: 0, role: 'S');
    return (
      deviceNo: (rows.first['device_no'] as int?) ?? 0,
      role: (rows.first['role'] as String?) ?? 'S',
    );
  }

  static Future<String?> _deviceName(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final name = rows.first['name'] as String?;
    return name == null || name.isEmpty ? null : name;
  }

  // ---- The Hub -------------------------------------------------------------

  /// HANDS DEVICE [deviceNo] CODES OF THE HUB'S POOL, product by product,
  /// when it holds fewer than half of what it should: up to [size] of a
  /// product — and never more than its share when the shop's stock of the
  /// product is short (the unsold codes of the shop divided by its devices;
  /// what does not divide stays with the Hub). The codes that expire first
  /// go first, as they are sold.
  ///
  /// One transaction; ordinary changes of the Hub's rows. Returns how many
  /// codes changed hands (0 on anything but a Hub, for a device that is
  /// removed or held, and when nothing was needed).
  Future<int> topUp(int deviceNo, {DateTime? now}) =>
      _db.transaction((txn) async {
        final self = await _self(txn);
        if (self.role != 'H' || deviceNo == self.deviceNo) return 0;
        final device = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
          whereArgs: [deviceNo],
          limit: 1,
        );
        if (device.isEmpty) return 0;
        final store = SyncStore(txn);
        if (await store.read('$holdPrefix$deviceNo') != null) return 0;
        // Restored from a backup: no card goes out until the devices have
        // reconciled (`HubRestore`, app 1.4.3).
        if ((await HubRestore.cardsAwaited(txn)).isNotEmpty) return 0;
        // Being moved to another device, or replaced by one (app 1.4.3):
        // the pool goes with the main device.
        try {
          await HubChange.checkCards(txn);
        } on CardsMovingException {
          return 0;
        }
        final size = await CodeLeases.size(txn);
        if (size <= 0) return 0;
        final at = _ms(now ?? ShopClock.now());
        final devices = ((await txn.rawQuery(
              'SELECT COUNT(*) AS n FROM devices WHERE revoked_at IS NULL',
            ))
                .first['n'] as int?) ??
            1;
        final products = await txn.rawQuery(
          "SELECT id, name FROM products WHERE kind = 'SERVICE' "
          'AND sold_from_code_stock = 1 AND is_active = 1 ORDER BY id',
        );
        var total = 0;
        for (final product in products) {
          final id = product['id']! as int;
          // Answered from the index alone.
          final free = ((await txn.rawQuery(
                'SELECT COUNT(*) AS n FROM voucher_codes '
                "WHERE product_id = ? AND status = 'AVAILABLE' "
                'AND $_unexpired',
                [id, at],
              ))
                  .first['n'] as int?) ??
              0;
          if (free == 0) continue;
          final target = free ~/ devices < size ? free ~/ devices : size;
          if (target <= 0) continue;
          final have = ((await txn.rawQuery(
                'SELECT COUNT(*) AS n FROM voucher_codes '
                "WHERE product_id = ? AND status = 'AVAILABLE' "
                'AND $_unexpired AND reserved_device_id = ?',
                [id, at, '$deviceNo'],
              ))
                  .first['n'] as int?) ??
              0;
          if (have * 2 >= target) continue;
          final picked = await txn.rawQuery(
            'SELECT id FROM voucher_codes '
            "WHERE product_id = ? AND status = 'AVAILABLE' AND $_unexpired "
            'AND reserved_device_id = ? AND $_notReleasedSql '
            'ORDER BY $_order LIMIT ?',
            [id, at, '${self.deviceNo}', target - have],
          );
          if (picked.isEmpty) continue;
          final given = await txn.rawUpdate(
            'UPDATE voucher_codes SET reserved_device_id = ? '
            'WHERE id IN (${List.filled(picked.length, '?').join(', ')}) '
            "AND status = 'AVAILABLE' AND reserved_device_id = ?",
            ['$deviceNo', for (final row in picked) row['id'], '${self.deviceNo}'],
          );
          if (given == 0) continue;
          total += given;
          await AuditRepository(txn).log(
            AuditAction.codeLease,
            productId: id,
            productName: product['name'] as String?,
            entityType: 'device',
            details: {
              'device': deviceNo,
              'device_name': device.first['name'],
              'count': given,
            },
          );
        }
        return total;
      });

  /// THE OWNER HANDS DEVICE [deviceNo] [count] CARDS OF ONE PRODUCT, BY
  /// HAND (app 1.4.3) — "give Counter 2 twenty". [count] of the Hub's OWN
  /// unsold, unexpired codes of [productId] become that device's, the ones
  /// that expire first going first; never a code the owner released from a
  /// removed device (that phone may still sell it). They go down with the
  /// device's next rows exactly like a block the Hub hands out by itself,
  /// and the device asks for their secrets the same way.
  ///
  /// Returns how many changed hands: fewer than [count] when the Hub has
  /// fewer, and 0 — nothing written at all — on anything but a Hub, for a
  /// device that is removed or unknown, for the Hub itself, and for a
  /// [count] that is none.
  ///
  /// THIS IS ON TOP OF THE BLOCKS: nothing takes a device's cards away for
  /// holding more than the block ([topUp] only ever adds, and adds nothing
  /// while the device holds half a block or more), and it works when the
  /// blocks are switched off (cards on the main device only).
  ///
  /// A DEVICE WHOSE CARDS WERE TAKEN BACK IS GIVEN CARDS AGAIN BY THE SAME
  /// ACT (when at least one card was handed): handing it cards and asking
  /// them back with its next answer would be nonsense. The audit line says
  /// so (`again`).
  ///
  /// One transaction; ordinary changes of the Hub's rows; audited
  /// (`CODE_LEASE_HAND`) with [approvedBy].
  Future<int> handOver(
    int deviceNo, {
    required int productId,
    required int count,
    DateTime? now,
    String? approvedBy,
  }) =>
      _db.transaction((txn) async {
        if (count <= 0) return 0;
        final self = await _self(txn);
        if (self.role != 'H' || deviceNo == self.deviceNo) return 0;
        final device = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ? AND is_hub = 0 AND revoked_at IS NULL',
          whereArgs: [deviceNo],
          limit: 1,
        );
        if (device.isEmpty) return 0;
        final product = await txn.query(
          'products',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (product.isEmpty) return 0;
        // Restored from a backup: no card goes out until the devices have
        // reconciled (`HubRestore`, app 1.4.3; `CardsAwaitedException`).
        await HubRestore.checkCards(txn);
        await HubChange.checkCards(txn);
        final picked = await txn.rawQuery(
          'SELECT id FROM voucher_codes '
          "WHERE product_id = ? AND status = 'AVAILABLE' AND $_unexpired "
          'AND reserved_device_id = ? AND $_notReleasedSql '
          'ORDER BY $_order LIMIT ?',
          [productId, _ms(now ?? ShopClock.now()), '${self.deviceNo}', count],
        );
        var given = 0;
        // (In pieces: an old SQLite takes 999 values in one statement.)
        for (var from = 0; from < picked.length; from += _handPiece) {
          final piece = picked.skip(from).take(_handPiece).toList();
          given += await txn.rawUpdate(
            'UPDATE voucher_codes SET reserved_device_id = ? '
            'WHERE id IN (${List.filled(piece.length, '?').join(', ')}) '
            "AND status = 'AVAILABLE' AND reserved_device_id = ?",
            ['$deviceNo', for (final row in piece) row['id'], '${self.deviceNo}'],
          );
        }
        if (given == 0) return 0;
        final store = SyncStore(txn);
        final held = await store.read('$holdPrefix$deviceNo') != null;
        if (held) await store.write('$holdPrefix$deviceNo', null);
        await AuditRepository(txn).log(
          AuditAction.codeLeaseHand,
          productId: productId,
          productName: product.first['name'] as String?,
          entityType: 'device',
          details: {
            'device': deviceNo,
            'device_name': device.first['name'],
            'count': given,
            'asked': given < count ? count : null,
            'again': held ? 1 : null,
            'approved_by': approvedBy,
          },
        );
        return given;
      });

  static const int _handPiece = 500;

  /// WHAT THE HUB COULD HAND OVER RIGHT NOW ([handOver]), product by
  /// product, by name: its own cards — unsold, unexpired, not released
  /// from a removed device. Only products it has any of; nothing on any
  /// other device.
  Future<List<HandableCards>> handable({DateTime? now}) async {
    final self = await _self(_db);
    if (self.role != 'H') return const [];
    final rows = await _db.rawQuery(
      'SELECT p.id, p.name, COUNT(*) AS n FROM voucher_codes '
      'JOIN products p ON p.id = voucher_codes.product_id '
      "WHERE voucher_codes.status = 'AVAILABLE' "
      'AND (voucher_codes.expiry_at IS NULL OR voucher_codes.expiry_at > ?) '
      'AND voucher_codes.reserved_device_id = ? AND $_notReleasedSql '
      'GROUP BY p.id ORDER BY p.name_norm, p.id',
      [_ms(now ?? ShopClock.now()), '${self.deviceNo}'],
    );
    return [
      for (final row in rows)
        HandableCards(
          productId: row['id']! as int,
          name: (row['name'] as String?) ?? '',
          count: (row['n'] as int?) ?? 0,
        ),
    ];
  }

  /// THE SECRETS OF CODES DEVICE [deviceNo] WAS HANDED: uuid (text) → the
  /// code in the clear, for the codes among [uuids] that are that device's
  /// and unsold. Sent over the encrypted connection only; never logged.
  Future<Map<String, String>> secrets(
    int deviceNo,
    Iterable<String> uuids,
    CodeCipher cipher,
  ) async {
    final out = <String, String>{};
    for (final hex in uuids.take(maxAsk)) {
      final uuid = SyncSchema.uuidFromText(hex);
      if (uuid == null) continue;
      // (A main device that was a counter — app 1.4.3 — reads the codes it
      // was handed then with its own secrets: [cipherSql].)
      final rows = await _db.rawQuery(
        'SELECT $cipherSql AS code_cipher FROM voucher_codes c '
        'WHERE c.uuid = ? '
        "AND c.reserved_device_id = ? AND c.status = 'AVAILABLE' LIMIT 1",
        [uuid, '$deviceNo'],
      );
      if (rows.isEmpty) continue;
      try {
        out[hex] = await cipher.decrypt(rows.first['code_cipher']! as Uint8List);
      } on CodeUnreadableException {
        // A code this Hub cannot read (a database restored without its
        // key): the device does not get it, and so does not sell it.
      }
    }
    return out;
  }

  /// How many secrets one question asks for.
  static const int maxAsk = 200;

  /// Whether device [deviceNo] is held: asked to give its codes back, and
  /// given none.
  static Future<bool> isHeld(DatabaseExecutor db, int deviceNo) async =>
      await SyncStore(db).read('$holdPrefix$deviceNo') != null;

  /// THE OWNER TAKES THE CARDS OF DEVICE [deviceNo] BACK ([on]) — it is
  /// asked to return what it has not sold the next time it is reached, and
  /// is handed nothing until the owner gives it cards again (not [on]).
  /// Written to the audit log (which is also what tells a connected device
  /// at once: the Hub's log has grown).
  ///
  /// [byDevice]: the device asked for it itself — it is about to leave the
  /// shop and gives its cards back first. A device undoes only a hold of
  /// its own (it did not leave after all), never the owner's.
  Future<void> setHold(
    int deviceNo, {
    required bool on,
    bool byDevice = false,
  }) =>
      _db.transaction((txn) async {
        final store = SyncStore(txn);
        final key = '$holdPrefix$deviceNo';
        final was = await store.read(key);
        if ((was != null) == on) return;
        if (!on && byDevice && was != _heldByDevice) return;
        await store.write(key, on ? (byDevice ? _heldByDevice : 1) : null);
        await AuditRepository(txn).log(
          AuditAction.codeLeaseRecall,
          entityType: 'device',
          details: {
            'device': deviceNo,
            'device_name': await _deviceName(txn, deviceNo),
            'on': on ? 1 : 0,
            'by_device': byDevice ? 1 : null,
          },
        );
      });

  static const int _heldByDevice = 2;

  /// How many unsold codes device [deviceNo] holds, by the Hub's books.
  static Future<int> heldBy(DatabaseExecutor db, int deviceNo) async =>
      ((await db.rawQuery(
        'SELECT COUNT(*) AS n FROM voucher_codes '
        "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
        ['$deviceNo'],
      ))
              .first['n'] as int?) ??
          0;

  /// DEVICE [deviceNo] IS REMOVED (inside the removal's transaction): the
  /// unsold codes it holds are frozen — the phone may still be selling
  /// them. Returns how many; with any, the owner finds the question in the
  /// review list.
  static Future<int> freeze(Transaction txn, int deviceNo) async {
    final frozen = await txn.rawUpdate(
      'UPDATE voucher_codes SET reserved_device_id = ? '
      "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
      [frozenOwner(deviceNo), '$deviceNo'],
    );
    await SyncStore(txn).write('$holdPrefix$deviceNo', null);
    if (frozen > 0) {
      final line = await AuditRepository(txn).log(
        AuditAction.codeLeaseFrozen,
        entityType: 'device',
        details: {
          'device': deviceNo,
          'device_name': await _deviceName(txn, deviceNo),
          'count': frozen,
        },
      );
      await ReviewList.open(txn, line);
    }
    return frozen;
  }

  /// How many codes are frozen with device [deviceNo].
  static Future<int> frozenWith(DatabaseExecutor db, int deviceNo) async =>
      ((await db.rawQuery(
        'SELECT COUNT(*) AS n FROM voucher_codes '
        "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
        [frozenOwner(deviceNo)],
      ))
              .first['n'] as int?) ??
          0;

  /// THE OWNER'S DECISION ABOUT THE CODES OF A DEVICE THAT IS GONE: they
  /// are the Hub's again and are sold. (The screen asked for the PIN and
  /// said what it means: a code that phone has sold meanwhile is then sold
  /// twice.) Returns how many; audited with [approvedBy].
  Future<int> releaseFrozen(int deviceNo, {String? approvedBy}) =>
      _db.transaction((txn) async {
        final self = await _self(txn);
        if (self.role != 'H') return 0;
        final store = SyncStore(txn);
        await _tidyReleased(txn);
        for (final row in await txn.rawQuery(
          'SELECT uuid FROM voucher_codes '
          "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
          [frozenOwner(deviceNo)],
        )) {
          await store.write(
            '$releasedPrefix${SyncSchema.uuidText(row['uuid'])}',
            deviceNo,
          );
        }
        final released = await txn.rawUpdate(
          'UPDATE voucher_codes SET reserved_device_id = ? '
          "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
          ['${self.deviceNo}', frozenOwner(deviceNo)],
        );
        await AuditRepository(txn).log(
          AuditAction.codeLeaseRelease,
          entityType: 'device',
          details: {
            'device': deviceNo,
            'device_name': await _deviceName(txn, deviceNo),
            'count': released,
            'approved_by': approvedBy,
          },
        );
        return released;
      });

  /// Forgets the released codes that are no longer in stock.
  static Future<void> _tidyReleased(Transaction txn) async {
    final store = SyncStore(txn);
    for (final key in (await store.readPrefix(releasedPrefix)).keys) {
      final uuid =
          SyncSchema.uuidFromText(key.substring(releasedPrefix.length));
      final still = uuid == null
          ? const <Map<String, Object?>>[]
          : await txn.rawQuery(
              'SELECT 1 FROM voucher_codes WHERE uuid = ? '
              "AND status = 'AVAILABLE' LIMIT 1",
              [uuid],
            );
      if (still.isEmpty) await store.write(key, null);
    }
  }

  /// THE OWNER'S OTHER DECISION: they stay frozen. Only a line in the audit
  /// log — the codes can still be released later, from the card stock.
  Future<int> keepFrozen(int deviceNo, {String? approvedBy}) =>
      _db.transaction((txn) async {
        final count = await frozenWith(txn, deviceNo);
        await AuditRepository(txn).log(
          AuditAction.codeLeaseKeep,
          entityType: 'device',
          details: {
            'device': deviceNo,
            'device_name': await _deviceName(txn, deviceNo),
            'count': count,
            'approved_by': approvedBy,
          },
        );
        return count;
      });

  /// Whether the audit log already says that code [codeId] was sold on
  /// invoice [one] AND on invoice [other] (`CODE_SOLD_TWICE`, either way
  /// round) — however it was learned: a greeting's `sold` ([reportSold]),
  /// the code row itself in an upload or a hand-in (`SyncReceiver`), a
  /// second time after a lost answer. TOLD AGAIN, NOTED ONCE; a third sale
  /// of the same code is news. A line that names no invoices (older ones)
  /// counts for every pair.
  static Future<bool> soldTwiceNoted(
    DatabaseExecutor db,
    Object? codeId,
    Object? one,
    Object? other,
  ) async {
    if (codeId is! int) return false;
    final lines = await db.rawQuery(
      "SELECT details FROM audit_log WHERE action = ? AND entity_type = 'code' "
      'AND entity_id = ?',
      [AuditAction.codeSoldTwice.db, codeId],
    );
    for (final line in lines) {
      final text = line['details'];
      Object? details;
      try {
        details = text is String ? jsonDecode(text) : null;
      } on FormatException {
        details = null;
      }
      if (details is! Map) return true;
      final said = {details['invoice_no'], details['other_invoice_no']};
      if (said.every((no) => no == null)) return true;
      if (said.contains(one) && said.contains(other)) return true;
    }
    return false;
  }

  /// Whether the main device's row of a card ([code]) says that it went to
  /// ANOTHER customer than the one of invoice [invoiceNo]: it is sold
  /// there — or it was, and the customer brought it back and it was taken
  /// as USED (void, still naming the sale it was on; chaos seed 3025 of the
  /// cards). Either way two customers were handed the same card.
  static bool soldElsewhere(Map<String, Object?> code, Object? invoiceNo) {
    final on = code['sold_invoice_no'];
    return on != invoiceNo &&
        (code['status'] == 'SOLD' || (code['status'] == 'VOID' && on != null));
  }

  /// A DEVICE THAT WAS REMOVED COMES BACK and says which codes it sold
  /// without ever uploading the sale ([sold]: uuid, time, invoice number).
  /// The Hub takes its word for every code nobody else has sold — frozen,
  /// or already released to the pool: either way it is not sold again —
  /// and notes the ones that were sold a second time meanwhile.
  Future<LateSales> reportSold(int deviceNo, List<Object?> sold) =>
      _db.transaction((txn) async {
        final self = await _self(txn);
        if (self.role != 'H') return const LateSales();
        final hub = '${self.deviceNo}';
        final name = await _deviceName(txn, deviceNo);
        final audit = AuditRepository(txn);
        var recorded = 0;
        var twice = 0;
        for (final item in sold.take(maxReport)) {
          if (item is! Map) continue;
          final uuid = SyncSchema.uuidFromText(item['u'] as String?);
          final invoiceNo = item['no'];
          final at = item['at'];
          if (uuid == null || invoiceNo is! int || at is! int) continue;
          final rows = await txn.rawQuery(
            'SELECT c.id, c.status, c.reserved_device_id, c.sold_invoice_no, '
            'c.product_id, p.name FROM voucher_codes c '
            'JOIN products p ON p.id = c.product_id WHERE c.uuid = ? LIMIT 1',
            [uuid],
          );
          if (rows.isEmpty) continue;
          final row = rows.first;
          final owner = row['reserved_device_id'];
          if (row['status'] == 'AVAILABLE' &&
              (owner == frozenOwner(deviceNo) ||
                  owner == '$deviceNo' ||
                  owner == hub)) {
            // In two steps, each one the Hub's own to make: the code is the
            // Hub's, then the Hub says it is sold (on that invoice — the
            // number is what attributes it to the device that sold it).
            await txn.update(
              'voucher_codes',
              {'reserved_device_id': hub},
              where: 'id = ?',
              whereArgs: [row['id']],
            );
            await txn.update(
              'voucher_codes',
              {
                'status': 'SOLD',
                'status_changed_at': at,
                'status_note': null,
                'sold_at': at,
                'sold_invoice_no': invoiceNo,
                'sold_customer_name': item['customer'] as String?,
              },
              where: "id = ? AND status = 'AVAILABLE'",
              whereArgs: [row['id']],
            );
            recorded++;
          } else if (soldElsewhere(row, invoiceNo)) {
            if (await soldTwiceNoted(
              txn,
              row['id'],
              row['sold_invoice_no'],
              invoiceNo,
            )) {
              continue;
            }
            twice++;
            final line = await audit.log(
              AuditAction.codeSoldTwice,
              productId: row['product_id'] as int?,
              productName: row['name'] as String?,
              entityType: 'code',
              entityId: row['id'] as int?,
              details: {
                'device': deviceNo,
                'device_name': name,
                'invoice_no': row['sold_invoice_no'],
                'other_invoice_no': invoiceNo,
              },
            );
            await ReviewList.open(txn, line);
          }
        }
        if (recorded > 0) {
          await audit.log(
            AuditAction.codeLateSale,
            entityType: 'device',
            details: {
              'device': deviceNo,
              'device_name': name,
              'count': recorded,
            },
          );
        }
        return LateSales(recorded: recorded, twice: twice);
      });

  /// How many sold codes one greeting reports.
  static const int maxReport = 500;

  /// WHAT EACH DEVICE HOLDS OF THE CARD STOCK — of [productId], or of every
  /// product — for the Hub's stock screens: the Hub first, then the
  /// devices by number; a removed device only while something is still
  /// frozen with it.
  Future<List<DeviceCodes>> perDevice({int? productId}) async {
    final devices = await _db.query('devices', orderBy: 'is_hub DESC, device_no');
    if (devices.isEmpty) return const [];
    final product = productId == null ? '' : ' AND product_id = ?';
    final free = <String, int>{
      for (final row in await _db.rawQuery(
        'SELECT reserved_device_id AS owner, COUNT(*) AS n '
        "FROM voucher_codes WHERE status = 'AVAILABLE'$product "
        'GROUP BY reserved_device_id',
        [?productId],
      ))
        '${row['owner']}': (row['n'] as int?) ?? 0,
    };
    // Whose a sale is: its invoice's number (a device is a range of
    // numbers), like every report by device.
    final sold = <int, int>{
      for (final row in await _db.rawQuery(
        'SELECT COALESCE(sold_invoice_no / ${SyncSchema.numberSpan}, '
        'CAST(device_id AS INTEGER)) AS device, COUNT(*) AS n '
        "FROM voucher_codes WHERE status = 'SOLD'$product GROUP BY 1",
        [?productId],
      ))
        (row['device'] as int?) ?? 0: (row['n'] as int?) ?? 0,
    };
    final store = SyncStore(_db);
    final held = await store.readPrefix(holdPrefix);
    return [
      for (final device in devices)
        if (device['revoked_at'] == null ||
            (free[frozenOwner(device['device_no']! as int)] ?? 0) > 0)
          DeviceCodes(
            deviceNo: device['device_no']! as int,
            name: (device['name'] as String?) ?? '',
            isHub: device['is_hub'] == 1,
            removed: device['revoked_at'] != null,
            held: held.containsKey('$holdPrefix${device['device_no']}'),
            free: free['${device['device_no']}'] ?? 0,
            sold: sold[device['device_no']] ?? 0,
            frozen: free[frozenOwner(device['device_no']! as int)] ?? 0,
          ),
    ];
  }

  // ---- A client ------------------------------------------------------------

  /// The codes this device was handed and holds no secret for yet (uuids as
  /// text; at most [maxAsk]).
  Future<List<String>> missing() async {
    final self = await _self(_db);
    if (self.role != 'C') return const [];
    final rows = await _db.rawQuery(
      'SELECT c.uuid FROM voucher_codes c '
      "WHERE c.status = 'AVAILABLE' AND c.reserved_device_id = ? "
      'AND NOT $hasCipherSql ORDER BY c.id LIMIT ?',
      ['${self.deviceNo}', maxAsk],
    );
    return [for (final row in rows) SyncSchema.uuidText(row['uuid'])];
  }

  /// Keeps the secrets the Hub sent ([plain]: uuid → code), each encrypted
  /// with this device's own key — for the codes that are still this
  /// device's. Returns how many were kept.
  Future<int> store(Map<String, String> plain, CodeCipher cipher) async {
    if (plain.isEmpty) return 0;
    final sealed = <String, Uint8List>{
      for (final MapEntry(:key, :value) in plain.entries)
        key: await cipher.encrypt(value),
    };
    return _db.transaction((txn) async {
      final self = await _self(txn);
      if (self.role != 'C') return 0;
      final store = SyncStore(txn);
      var kept = 0;
      for (final MapEntry(key: hex, value: blob) in sealed.entries) {
        final uuid = SyncSchema.uuidFromText(hex);
        if (uuid == null) continue;
        final rows = await txn.rawQuery(
          'SELECT 1 FROM voucher_codes WHERE uuid = ? '
          "AND reserved_device_id = ? AND status = 'AVAILABLE' LIMIT 1",
          [uuid, '${self.deviceNo}'],
        );
        if (rows.isEmpty) continue;
        await store.write('$cipherPrefix$hex', blob);
        kept++;
      }
      return kept;
    });
  }

  /// THIS DEVICE GIVES BACK EVERY CODE IT HAS NOT SOLD: its own copy of
  /// each secret is destroyed and the code is the Hub's again — in one
  /// transaction of this device's, BEFORE the Hub hears of it (the change
  /// goes up like a sale does). If the message never arrives, the codes
  /// stay "with this device" on the Hub's books and nobody sells them:
  /// safe. [onlyExpired]: only codes past their expiry, which this device
  /// would not sell anyway. Returns how many.
  Future<int> giveBack({bool onlyExpired = false, DateTime? now}) =>
      _db.transaction((txn) async {
        final self = await _self(txn);
        if (self.role != 'C') return 0;
        final hubs = await txn.query(
          'devices',
          columns: ['device_no'],
          where: 'is_hub = 1',
          limit: 1,
        );
        final hub = hubs.isEmpty ? 0 : (hubs.first['device_no'] as int?) ?? 0;
        final expired = onlyExpired
            ? ' AND expiry_at IS NOT NULL AND expiry_at <= ?'
            : '';
        final args = [
          '${self.deviceNo}',
          if (onlyExpired) _ms(now ?? ShopClock.now()),
        ];
        final rows = await txn.rawQuery(
          'SELECT id, uuid FROM voucher_codes '
          "WHERE status = 'AVAILABLE' AND reserved_device_id = ?$expired",
          args,
        );
        if (rows.isEmpty) return 0;
        final store = SyncStore(txn);
        for (final row in rows) {
          await store.write(cipherKey(row['uuid']), null);
          await txn.update(
            'voucher_codes',
            {'reserved_device_id': '$hub'},
            where: "id = ? AND status = 'AVAILABLE'",
            whereArgs: [row['id']],
          );
        }
        await AuditRepository(txn).log(
          AuditAction.codeLeaseReturn,
          entityType: 'device',
          details: {
            'device': self.deviceNo,
            'count': rows.length,
            'expired': onlyExpired ? 1 : null,
          },
        );
        return rows.length;
      });

  /// The codes this device sold and the Hub has not acknowledged (uuid,
  /// time, invoice number, customer) — said in every greeting, so that a
  /// device that was removed can still tell the shop which of its codes
  /// are gone ([reportSold]).
  Future<List<Map<String, Object?>>> soldUnsent() async {
    final self = await _self(_db);
    if (self.role != 'C') return const [];
    final rows = await _db.rawQuery(
      'SELECT DISTINCT c.uuid, c.sold_at, c.sold_invoice_no, '
      'c.sold_customer_name FROM change_log l '
      'JOIN voucher_codes c ON c.uuid = l.row_uuid '
      "WHERE l.tbl = ? AND c.status = 'SOLD' AND c.reserved_device_id = ? "
      'AND c.sold_invoice_no IS NOT NULL AND c.sold_at IS NOT NULL '
      'LIMIT ?',
      [SyncSchema.tableNo['voucher_codes'], '${self.deviceNo}', maxReport],
    );
    return [
      for (final row in rows)
        {
          'u': SyncSchema.uuidText(row['uuid']),
          'at': row['sold_at'],
          'no': row['sold_invoice_no'],
          'customer': ?row['sold_customer_name'],
        },
    ];
  }

  /// How many codes this device can sell right now (all products).
  Future<int> sellableHere({DateTime? now}) async {
    final self = await _self(_db);
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS n FROM voucher_codes c '
      "WHERE c.status = 'AVAILABLE' AND c.reserved_device_id = ? "
      'AND (c.expiry_at IS NULL OR c.expiry_at > ?)'
      '${self.role == 'C' ? ' AND $hasCipherSql' : ''}',
      ['${self.deviceNo}', _ms(now ?? ShopClock.now())],
    );
    return (rows.first['n'] as int?) ?? 0;
  }
}
