import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/security/code_cipher.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../repositories/audit_repository.dart';
import '../repositories/sync_repository.dart';
import 'code_leases.dart';
import 'sync_store.dart';

/// The card key that was given does not read the old main device's cards
/// (another phone's backup, or the wrong password gave another file).
/// Nothing was changed.
class WrongCardKeyException implements Exception {
  const WrongCardKeyException();

  @override
  String toString() => 'WrongCardKeyException';
}

/// THE OLD MAIN DEVICE'S CARD KEY COMES TO THIS MAIN DEVICE (app 1.4.3,
/// plan §4.R): from a backup of the old main device (its `secrets.bin`
/// holds the whole `CodeCipher.keyName` entry), or from the old main device
/// itself (a move; a device that came back as a counter).
///
/// Every card code of the shop's books was encrypted with the OLD MAIN
/// DEVICE'S key — on every device, since `code_cipher` travels with the
/// row. So THIS device takes that key as its own, and encrypts again with
/// it only what it encrypted itself: the codes it loaded since it became
/// the main device and the secrets of the codes it was handed as a counter
/// (`lease:`). The lookup hashes of the codes it loaded are made again with
/// the old key's HMAC half (a card loaded on both devices is found to be
/// one card: the copy that is not sold is voided). Then the old main
/// device's pool is this device's, audit `CODE_KEY_IMPORT`.
///
/// CRASH-SAFE, in this order, each step done again harmlessly:
/// 1. the marker (`keyimport` = the pool's device) in the database;
/// 2. the Keystore: this device's key kept as `CodeCipher.previousKeyName`,
///    the imported one written as the key — from here on a code encrypted
///    with either key decrypts, so sales go on all along;
/// 3. the codes and secrets that the previous key reads are encrypted
///    again, a chunk per transaction;
/// 4. one transaction: the pool becomes this device's, the marker goes,
///    the audit line;
/// 5. the previous key goes.
/// A second run ([resume], at every start) finishes a half-done one.
class CodeKeyImport {
  CodeKeyImport(this._db, this._cipher);

  final Database _db;
  final CodeCipher _cipher;

  /// `sync_state`: an import that has not finished (JSON: `pool`, `via`,
  /// `approved_by`).
  static const String markerKey = 'keyimport';

  static const int _chunk = 300;

  /// Codes and secrets encrypted again, and duplicates voided, by this run.
  int reencrypted = 0;
  int duplicates = 0;

  /// IMPORTS [key] (64 bytes) and takes the pool of device [pool]. Throws
  /// [WrongCardKeyException] when the key reads none of that pool's codes.
  /// Returns how many unsold codes became this device's.
  Future<int> run(
    Uint8List key, {
    required int pool,
    required String approvedBy,
    String via = 'backup',
    bool check = true,
  }) async {
    if (key.length != 64) throw const WrongCardKeyException();
    // ([check] false: the key came from the device itself, over its own
    // session — `HubChange.receiveHandOver`.)
    if (check && !await verifies(_db, key, pool)) {
      throw const WrongCardKeyException();
    }
    // Anything half-done first.
    await resume();
    await SyncStore(_db).write(
      markerKey,
      jsonEncode({'pool': pool, 'via': via, 'approved_by': approvedBy}),
    );
    await stage(key);
    return resume();
  }

  /// Whether [key] reads the codes of device [pool]'s pool (or, when that
  /// holds none, a code this device cannot read with its own key). True
  /// when there is nothing to read.
  static Future<bool> verifies(
    DatabaseExecutor db,
    Uint8List key,
    int pool,
  ) async {
    final candidate = CodeCipher(
      InMemoryKeyStore()..values[CodeCipher.keyName] = base64Encode(key),
    );
    var rows = await db.rawQuery(
      'SELECT code_cipher FROM voucher_codes WHERE reserved_device_id = ? '
      'LIMIT 5',
      ['$pool'],
    );
    if (rows.isEmpty) {
      rows = await db.rawQuery(
        'SELECT code_cipher FROM voucher_codes ORDER BY id LIMIT 5',
      );
    }
    if (rows.isEmpty) return true;
    for (final row in rows) {
      try {
        await candidate.decrypt(row['code_cipher']! as Uint8List);
        return true;
      } on CodeUnreadableException {
        continue;
      }
    }
    return false;
  }

  /// Step 2: the Keystore holds [key] as this device's card key, and the
  /// key it had as the previous one (kept until [resume] is done with it).
  Future<void> stage(Uint8List key) async {
    final store = _cipher.store;
    final imported = base64Encode(key);
    final current = await store.read(CodeCipher.keyName);
    if (current == imported) {
      _cipher.forget();
      return;
    }
    if (current != null &&
        await store.read(CodeCipher.previousKeyName) == null) {
      await store.write(CodeCipher.previousKeyName, current);
    }
    await store.write(CodeCipher.keyName, imported);
    _cipher.forget();
  }

  /// Steps 3–5 of whatever import is under way (nothing when none is).
  /// Returns how many unsold codes became this device's.
  Future<int> resume() async {
    final store = _cipher.store;
    final previous = await store.read(CodeCipher.previousKeyName);
    if (previous != null) {
      await _encryptAgain(
        CodeCipher(
          InMemoryKeyStore()..values[CodeCipher.keyName] = previous,
        ),
      );
    }
    final taken = await _takePool();
    if (previous != null) {
      await store.delete(CodeCipher.previousKeyName);
      _cipher.forget();
    }
    return taken;
  }

  /// Step 3: what [before] reads is encrypted again with this device's key.
  Future<void> _encryptAgain(CodeCipher before) async {
    final hasher = await _cipher.hasher();
    var after = 0;
    while (true) {
      final rows = await _db.rawQuery(
        'SELECT id, product_id, code_cipher, code_hash, status '
        'FROM voucher_codes WHERE id > ? ORDER BY id LIMIT $_chunk',
        [after],
      );
      if (rows.isEmpty) break;
      after = rows.last['id']! as int;
      final changes = <(Map<String, Object?>, Uint8List, String)>[];
      for (final row in rows) {
        final String plain;
        try {
          plain = await before.decrypt(row['code_cipher']! as Uint8List);
        } on CodeUnreadableException {
          continue;
        }
        changes.add((row, await _cipher.encrypt(plain), hasher(plain)));
      }
      if (changes.isEmpty) continue;
      await _db.transaction((txn) async {
        for (final (row, cipher, hash) in changes) {
          final id = row['id']! as int;
          final same = await txn.rawQuery(
            'SELECT id, status FROM voucher_codes '
            'WHERE product_id = ? AND code_hash = ? AND id != ? LIMIT 1',
            [row['product_id'], hash, id],
          );
          final values = <String, Object?>{'code_cipher': cipher};
          if (same.isEmpty) {
            values['code_hash'] = hash;
          } else {
            // THE SAME CARD WAS LOADED ON BOTH DEVICES: this row keeps its
            // hash, and the copy that is not sold is voided (this one when
            // neither is).
            duplicates++;
            final now = DateTime.now().toUtc().millisecondsSinceEpoch;
            if (row['status'] == 'AVAILABLE') {
              values['status'] = 'VOID';
              values['status_changed_at'] = now;
              values['status_note'] = 'duplicate';
            } else if (same.first['status'] == 'AVAILABLE') {
              await txn.update(
                'voucher_codes',
                {
                  'status': 'VOID',
                  'status_changed_at': now,
                  'status_note': 'duplicate',
                },
                where: 'id = ?',
                whereArgs: [same.first['id']],
              );
            }
          }
          final written = await txn.update(
            'voucher_codes',
            values,
            where: 'id = ? AND code_cipher = ?',
            whereArgs: [id, row['code_cipher']],
          );
          reencrypted += written;
        }
      });
    }
    // The secrets of the codes this device was handed.
    final secrets = await SyncStore(_db).readPrefix(CodeLeases.cipherPrefix);
    final again = <String, Uint8List>{};
    for (final MapEntry(:key, :value) in secrets.entries) {
      if (value is! Uint8List) continue;
      try {
        again[key] = await _cipher.encrypt(await before.decrypt(value));
      } on CodeUnreadableException {
        continue;
      }
    }
    if (again.isNotEmpty) {
      await _db.transaction((txn) async {
        final store = SyncStore(txn);
        for (final MapEntry(:key, :value) in again.entries) {
          await store.write(key, value);
        }
      });
      reencrypted += again.length;
    }
  }

  /// Step 4: the pool becomes this main device's — only when this device's
  /// key reads it (a marker left by a crash before the key was stored
  /// waits for the key to be given again).
  Future<int> _takePool() async {
    final marker = await SyncStore(_db).readString(markerKey);
    if (marker == null) return 0;
    final json = (jsonDecode(marker) as Map).cast<String, Object?>();
    final pool = json['pool'];
    if (pool is! int) {
      await SyncStore(_db).write(markerKey, null);
      return 0;
    }
    final identity = await SyncRepository(_db).identity();
    if (identity == null || identity.role != DeviceRole.hub) return 0;
    final sample = await _db.rawQuery(
      'SELECT code_cipher FROM voucher_codes '
      "WHERE status = 'AVAILABLE' AND reserved_device_id = ? LIMIT 1",
      ['$pool'],
    );
    if (sample.isNotEmpty) {
      try {
        await _cipher.decrypt(sample.first['code_cipher']! as Uint8List);
      } on CodeUnreadableException {
        return 0;
      }
    }
    return _db.transaction((txn) async {
      final taken = await txn.rawUpdate(
        'UPDATE voucher_codes SET reserved_device_id = ? '
        "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
        ['${identity.deviceNo}', '$pool'],
      );
      final store = SyncStore(txn);
      await store.write(markerKey, null);
      if (await store.read('nokey') == pool) await store.write('nokey', null);
      final name = await txn.query(
        'devices',
        columns: ['name'],
        where: 'device_no = ?',
        whereArgs: [pool],
        limit: 1,
      );
      final approvedBy = json['approved_by'];
      await AuditRepository(txn).log(
        AuditAction.codeKeyImport,
        entityType: 'device',
        details: {
          'from': pool,
          'device_name': name.isEmpty ? null : name.first['name'],
          'codes': taken,
          if (reencrypted > 0) 'reencrypted': reencrypted,
          if (duplicates > 0) 'duplicates': duplicates,
          'via': json['via'],
          if (approvedBy is String && approvedBy.isNotEmpty)
            'approved_by': approvedBy,
        },
      );
      return taken;
    });
  }

  /// "WRITE THEM OFF": the unsold codes of device [pool]'s pool are voided
  /// (the old main device's key is lost for good). One transaction,
  /// audited (`CODE_WRITE_OFF`). Returns how many.
  static Future<int> writeOff(
    Database db, {
    required int pool,
    required String approvedBy,
    DateTime? now,
  }) =>
      db.transaction((txn) async {
        final identity = (await SyncRepository(txn).identity())!;
        if (identity.role != DeviceRole.hub || pool == identity.deviceNo) {
          return 0;
        }
        final count = await txn.rawUpdate(
          "UPDATE voucher_codes SET status = 'VOID', status_changed_at = ?, "
          "status_note = 'written off' "
          "WHERE status = 'AVAILABLE' AND reserved_device_id = ?",
          [(now ?? DateTime.now()).toUtc().millisecondsSinceEpoch, '$pool'],
        );
        final store = SyncStore(txn);
        if (await store.read('nokey') == pool) await store.write('nokey', null);
        final name = await txn.query(
          'devices',
          columns: ['name'],
          where: 'device_no = ?',
          whereArgs: [pool],
          limit: 1,
        );
        await AuditRepository(txn).log(
          AuditAction.codeWriteOff,
          entityType: 'device',
          details: {
            'from': pool,
            'device_name': name.isEmpty ? null : name.first['name'],
            'count': count,
            'approved_by': approvedBy,
          },
        );
        return count;
      });
}
