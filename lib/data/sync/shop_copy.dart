import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../backup/database_snapshot.dart';
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/counter_repository.dart';
import '../repositories/stock_levels.dart';
import '../repositories/sync_repository.dart';
import 'field_copy.dart';
import 'sync_protocol.dart';
import 'sync_store.dart';

/// A whole copy of the shop, as a file, and where it stands in the Hub's
/// change log.
class ShopCopyInfo {
  const ShopCopyInfo({
    required this.path,
    required this.seq,
    required this.size,
    required this.sha256,
    required this.schemaVersion,
    this.view,
  });

  factory ShopCopyInfo.fromJson(Map<String, Object?> json, String path) =>
      ShopCopyInfo(
        path: path,
        seq: json['seq']! as int,
        size: json['size']! as int,
        sha256: json['sha256']! as String,
        schemaVersion: json['schema']! as int,
      );

  final String path;

  /// The last line of the Hub's log the copy includes: the device that
  /// installs the copy goes on pulling from here.
  final int seq;
  final int size;
  final String sha256;
  final int schemaVersion;

  /// Main device: whose copy it is, when it is a field phone's.
  final FieldView? view;

  Map<String, Object?> toJson() => {
        'seq': seq,
        'size': size,
        'sha256': sha256,
        'schema': schemaVersion,
      };
}

/// The copy that arrived is not the copy that was sent, or cannot become
/// this device's database.
class ShopCopyException implements Exception {
  const ShopCopyException(this.detail);

  final String detail;

  @override
  String toString() => 'ShopCopyException($detail)';
}

/// THE FIRST COPY OF THE SHOP a joining device gets: the Hub's whole
/// database as one file, taken at ONE moment (`snapshotDatabase` — the same
/// copy a backup is made from, tested since 1.1), together with the line
/// of the Hub's change log of that same moment. From that line on the
/// device pulls like any other.
///
/// The Hub's cashier waits for the copy as for a backup: a second or two in
/// a large shop, once per device added. (The design sketched a copy in
/// small pieces that never makes the Hub wait; a copy of one moment needs
/// no repair afterwards and was chosen for the first version — see
/// docs/sync-design.md, "What building 1.4a settled".)
///
/// WHAT IS NOT IN THE FILE: the Hub's own identity, its change log and
/// what it knows of its devices (`snapshotLocalTables`), its licence, and —
/// removed here — everything else that is one device's own: its device and
/// printer settings, its lock-out counters, its undo lists, its tombstones.
abstract final class ShopCopy {
  /// Tables of one device whose rows the copy must not carry.
  static const List<String> _hubsOwn = [
    'user_pin_guards',
    'price_change_items',
    'price_changes',
    'cost_change_items',
    'cost_changes',
    'deleted_rows',
    'counters',
    'local_setting_keys',
    'stock_drafts',
    'import_rows',
    'import_runs',
  ];

  /// HUB: writes the copy to [path]. [forDevice]: the device it is for — a
  /// field phone's (app 2.0.7) is the reduced one, and what it leaves out was
  /// never in the file.
  static Future<ShopCopyInfo> make(
    Database hub,
    String path, {
    required DatabaseFactory factory,
    int? forDevice,
  }) async {
    var seq = 0;
    FieldView? view;
    final info = await snapshotDatabase(
      hub,
      path,
      factory: factory,
      alsoRead: (txn) async => seq = await SyncRepository(txn).head(),
      filterOf: (txn) async {
        final seen = view =
            forDevice == null ? null : await FieldView.of(txn, forDevice);
        if (seen == null) return null;
        final own = SettingsKeys.localKeys.map((key) => "'$key'").join(', ');
        return (
          without: seen.columnsOf,
          where: (table) => _hubsOwn.contains(table)
              ? '0'
              : table == 'settings'
                  ? 't.key NOT IN ($own)'
                  : seen.where(table),
        );
      },
    );
    final copy = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      // A file without the device row: no trigger of the sync does
      // anything in it.
      await copy.transaction((txn) async {
        final local = SettingsKeys.localKeys;
        await txn.delete(
          'settings',
          where: 'key IN (${List.filled(local.length, '?').join(', ')})',
          whereArgs: local,
        );
        for (final table in _hubsOwn) {
          await txn.delete(table);
        }
      });
    } finally {
      await copy.close();
    }
    final file = File(path);
    return ShopCopyInfo(
      path: path,
      seq: seq,
      size: await file.length(),
      sha256: await digestOf(file),
      schemaVersion: info.schemaVersion,
      view: view,
    );
  }

  static Future<String> digestOf(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  /// CLIENT: turns the received file at [path] into THIS device's database
  /// of the shop — checked first, then given this device's own identity,
  /// its own settings and its place in the shop. The file is ready to be
  /// swapped in for the live database afterwards (`RestoreJournal`); until
  /// then nothing of the device's own data has been touched.
  ///
  /// [own] is the device as it is now; [ownSettings] its device and printer
  /// settings rows (`DeviceRepository.ownSettingRows`); [backupName] the
  /// file its own data was backed up to before.
  static Future<void> prepare(
    ShopCopyInfo copy, {
    required DatabaseFactory factory,
    required PairGrant grant,
    required DeviceIdentity own,
    required List<Map<String, Object?>> ownSettings,
    required String hubAddress,
    String backupName = '',
    int clockOffsetMs = 0,
    DateTime? now,
  }) async {
    final file = File(copy.path);
    if (!await file.exists() || await file.length() != copy.size) {
      throw const ShopCopyException('size');
    }
    if (await digestOf(file) != copy.sha256) {
      throw const ShopCopyException('digest');
    }
    final int version;
    try {
      version = await AppDatabase.fileVersion(copy.path, factory: factory);
    } on Object {
      throw const ShopCopyException('not a database');
    }
    if (version != AppDatabase.schemaVersion ||
        version != copy.schemaVersion) {
      throw ShopCopyException('schema version $version');
    }
    final at = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final db = await AppDatabase.open(factory: factory, path: copy.path);
    try {
      final integrity = await db.db.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.first.values.first != 'ok') {
        throw const ShopCopyException('integrity');
      }
      if ((await db.db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw const ShopCopyException('foreign keys');
      }
      await db.db.transaction((txn) async {
        // THIS DEVICE, in its new shop. Until the last statement of this
        // transaction the sync triggers stand still: what follows is not a
        // change made in the shop.
        await txn.delete('local_state');
        await txn.insert('local_state', {
          'id': 1,
          'device_id': own.deviceId,
          // A new phone that REPLACES a device (app 1.4.3, `grant.starts`)
          // takes that device's name, and numbers its papers with that
          // device's prefix.
          'device_name': grant.starts != null && grant.name != null
              ? grant.name
              : own.deviceName,
          'number_prefix': own.numberPrefix.isNotEmpty && grant.starts == null
              ? own.numberPrefix
              : grant.prefix,
          'user_id': null,
          'paused': 1,
          'created_at': own.createdAt?.toUtc().millisecondsSinceEpoch ?? at,
          'device_no': grant.deviceNo,
          'role': DeviceRole.client.db,
          'shop_id': grant.shopId,
          'epoch': grant.epoch,
          'clock_offset_ms': clockOffsetMs,
          'ro_mask': grant.field
              ? FieldCopy.readOnlyMask
              : SyncSchema.clientReadOnlyMask,
          'field_copy': grant.field ? 1 : 0,
        });
        for (final table in snapshotLocalTables) {
          if (table != 'local_state') await txn.delete(table);
        }
        // Its own device and printer settings; never the Hub's.
        final local = SettingsKeys.localKeys;
        await txn.delete(
          'settings',
          where: 'key IN (${List.filled(local.length, '?').join(', ')})',
          whereArgs: local,
        );
        for (final row in ownSettings) {
          await txn.insert('settings', {
            'key': row['key'],
            'value': row['value'],
            'updated_at': row['updated_at'] ?? at,
          });
        }
        await SyncSchema.fill(
          txn,
          'settings',
          deviceNo: grant.deviceNo,
          at: at,
        );
        await SyncRepository(txn).refreshLocalSettingKeys();
        // ITS OWN NUMBERS: device N numbers from N × 10⁹ + 1 and never
        // leaves its block.
        //
        // A DEVICE THAT COMES BACK (the same install is given its old
        // number again) GOES ON WHERE ITS UPLOADED WORK STOPS (app 1.4b):
        // the copy holds what this device sent to the Hub before, and a
        // number of its block that is in there is taken.
        await txn.delete('counters');
        final base = grant.deviceNo * SyncSchema.numberSpan;
        final top = base + SyncSchema.numberSpan - 1;
        for (final (name, table, column) in CounterRepository.documents) {
          final used = await txn.rawQuery(
            'SELECT MAX("$column") AS n FROM "$table" '
            'WHERE "$column" BETWEEN ? AND ?',
            [base, top],
          );
          var value = (used.first['n'] as int?) ?? base;
          // …and a phone that replaces a device goes on above that device's
          // last number (the grant says where: the next number is
          // base + start).
          final start = grant.starts?[name];
          if (start != null && base + start - 1 > value) {
            value = base + start - 1;
          }
          await txn.insert('counters', {
            'name': name,
            'value': value,
            'block_end': top,
          });
        }
        final store = SyncStore(txn);
        await store.write(SyncStore.cursor, copy.seq);
        await store.write(SyncStore.hubKey, grant.hubKey);
        await store.write(SyncStore.hubAddress, hubAddress);
        await store.write(SyncStore.hubName, grant.hubName);
        await store.write(SyncStore.lastSyncAt, at);
        await store.write(SyncStore.lastSeenAt, at);
        await store.write(SyncStore.rulesVersion, SyncRepository.clientRules);
        // What the shop's stock movements add up to, worked out here.
        await StockLevels.rebuild(txn);
        await txn.update('local_state', {'paused': 0}, where: 'id = 1');
        // The first line this device writes in its shop — its own row, in
        // its own change log.
        await AuditRepository(txn).log(
          AuditAction.deviceJoin,
          entityType: 'device',
          details: {
            'device_no': grant.deviceNo,
            'shop': grant.shopName,
            'hub': grant.hubName,
            // Where this phone's own data went before the shop's took its
            // place.
            if (backupName.isNotEmpty) 'backup': backupName,
          },
        );
      });
    } finally {
      await db.close();
    }
  }

  /// The bytes of [file] in pieces of [SyncProtocol.snapshotChunkBytes].
  static Stream<Uint8List> chunks(File file) async* {
    final input = await file.open();
    try {
      while (true) {
        final chunk = await input.read(SyncProtocol.snapshotChunkBytes);
        if (chunk.isEmpty) break;
        yield chunk;
      }
    } finally {
      await input.close();
    }
  }
}
