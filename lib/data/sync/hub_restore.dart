import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/sync_repository.dart';
import 'device_repository.dart';
import 'reconcile.dart';
import 'sync_store.dart';

/// The backup belongs to ANOTHER SHOP than the one this main device runs:
/// restoring it would make this device the main device of a shop whose
/// other devices hold none of its rows. Refused before anything changed.
class ForeignBackupException implements Exception {
  const ForeignBackupException();

  @override
  String toString() => 'ForeignBackupException';
}

/// THE CARD GUARD AFTER A RESTORE OF THE MAIN DEVICE: no card is sold or
/// handed out until every active device in [devices] (their names) has
/// compared its data with this device — a code sold after the backup is
/// sold on some device's copy, and only that comparison brings it back.
class CardsAwaitedException implements Exception {
  const CardsAwaitedException(this.devices);

  final List<String> devices;

  @override
  String toString() => 'CardsAwaitedException(${devices.join(', ')})';
}

/// What a MAIN DEVICE is in its shop, read from the LIVE database just
/// before a backup is restored over it ([HubRestore.capture]) — and put
/// back into the restored file ([HubRestore.apply]).
class HubSeat {
  HubSeat._({
    required this.state,
    required this.devices,
    required this.peers,
    required this.counters,
    required this.kept,
    required this.logHead,
  });

  /// `local_state` (one row).
  final Map<String, Object?> state;

  /// Every row of `devices`, whole.
  final List<Map<String, Object?>> devices;

  /// Every row of `sync_peers` (the other devices' keys and positions).
  final List<Map<String, Object?>> peers;

  /// `counters`, name → value.
  final Map<String, int> counters;

  /// The `sync_state` keys a restore keeps ([HubRestore.keptPrefixes]).
  final Map<String, Object?> kept;

  /// The highest sequence the live change log ever gave.
  final int logHead;

  int get epoch => (state['epoch'] as int?) ?? 0;
  int get deviceNo => (state['device_no'] as int?) ?? 0;
}

/// RESTORING A BACKUP ON THE SHOP'S MAIN DEVICE (app 1.4.3, design §12.2).
///
/// A counter restores nothing while paired (`PairedDeviceException`). The
/// main device restores — and AFTERWARDS IT IS STILL THE SHOP'S MAIN
/// DEVICE: its role, the shop id, the `devices` rows and the peers' keys
/// are the LIVE database's, never the backup's. All of it is written into
/// the restored copy in the SAME transaction that makes the copy this
/// device's (`BackupService._prepare`, before the swap — one crash-safe
/// step: until the swap the live file is untouched, after it the restored
/// file is complete):
/// - the epoch goes up ([Reconcile.raiseEpoch], above the live one): every
///   device reconciles at its next connection and brings back what it holds
///   that the backup lacked;
/// - every document counter stands at the HIGHER of the live and the
///   restored value: numbers given after the backup come back with the
///   other devices' copies and are never given again; the change log goes
///   on above the live log's head (a position the devices knew never
///   names a new line);
/// - of `sync_state` only what decides about devices and cards stays
///   ([keptPrefixes]); the rest is dropped (it described the live data);
/// - CARD CODES ([guardKey]): no card is sold or handed out here until
///   every active device has reconciled — statuses come back first. The
///   owner ends the wait for a device that will never come by removing it.
/// - audit `HUB_RESTORE` (besides `BACKUP_RESTORE`).
abstract final class HubRestore {
  /// `sync_state` of the main device: the epoch since which card codes wait
  /// for the devices to reconcile ([cardsAwaited]).
  static const String guardKey = 'guard:codes';

  /// The `sync_state` keys a restore keeps: released codes (`rel:`), held
  /// leases (`hold:`), removed devices' positions (`gone:`), retired
  /// devices (`retired:`) — and this device's own lease secrets
  /// (`lease:`; a promoted main device sells its own lease with them).
  static const List<String> keptPrefixes = [
    'rel:',
    'hold:',
    'gone:',
    'retired:',
    'lease:',
  ];

  /// What the live database is in its shop; null on a device that is not
  /// a main device (a standalone device restores as it always did).
  static Future<HubSeat?> capture(Database live) async {
    final state = await live.query('local_state', where: 'id = 1', limit: 1);
    if (state.isEmpty || state.first['role'] != DeviceRole.hub.db) return null;
    final store = SyncStore(live);
    final kept = <String, Object?>{
      for (final prefix in keptPrefixes) ...await store.readPrefix(prefix),
    };
    final head = await live.rawQuery(
      "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
    );
    final floor = await SyncRepository(live).floor();
    final seq = head.isEmpty ? 0 : (head.first['seq'] as int?) ?? 0;
    return HubSeat._(
      state: Map.of(state.first),
      devices: [
        for (final row in await live.query('devices', orderBy: 'id'))
          Map.of(row),
      ],
      peers: [for (final row in await live.query('sync_peers')) Map.of(row)],
      counters: {
        for (final row in await live.query('counters'))
          row['name']! as String: (row['value'] as int?) ?? 0,
      },
      kept: kept,
      logHead: seq > floor ? seq : floor,
    );
  }

  /// WHETHER THE RESTORED COPY [staged] IS THIS SHOP'S. A backup made
  /// since the shop has had several devices holds `devices` rows: one of
  /// them must be one of the live ones. One made before (no `devices` row)
  /// is this shop's when some of its rows are rows the live database has —
  /// a row keeps its uuid on every device and in every backup. [version]:
  /// the schema the backup was made with — before 13 rows had no uuid
  /// (they were given new ones when it was opened), and nothing tells.
  static Future<bool> sameShop(
    DatabaseExecutor staged,
    Database live,
    HubSeat seat, {
    required int version,
  }) async {
    if (version < 13) return true;
    final own = {
      for (final row in seat.devices)
        if (row['uuid'] != null) SyncSchema.uuidText(row['uuid']),
    };
    final theirs = await staged.query('devices', columns: ['uuid']);
    if (theirs.isNotEmpty) {
      return theirs.any(
        (row) => own.contains(SyncSchema.uuidText(row['uuid'])),
      );
    }
    var any = false;
    for (final table in const ['products', 'customers', 'invoices', 'units']) {
      final rows = await staged.rawQuery(
        'SELECT uuid FROM "$table" WHERE uuid IS NOT NULL ORDER BY id LIMIT 200',
      );
      if (rows.isEmpty) continue;
      any = true;
      final uuids = [for (final row in rows) row['uuid']];
      final found = await live.rawQuery(
        'SELECT 1 FROM "$table" WHERE uuid IN '
        '(${List.filled(uuids.length, '?').join(', ')}) LIMIT 1',
        uuids,
      );
      if (found.isNotEmpty) return true;
    }
    // A backup with no shop data at all takes nothing from anybody.
    return !any;
  }

  /// Makes the restored copy (inside [txn], AFTER
  /// `SyncRepository.adoptIdentity`) this shop's main device again — see
  /// the class comment. [backupAt]: when the backup was made (for the
  /// audit line). Returns the new epoch.
  static Future<int> apply(
    Transaction txn,
    HubSeat seat, {
    required DateTime backupAt,
  }) async {
    await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;

    // THE DEVICE: what the live database was in its shop.
    await txn.update(
      'local_state',
      {
        'device_no': seat.deviceNo,
        'role': DeviceRole.hub.db,
        'shop_id': seat.state['shop_id'],
        'epoch': seat.epoch,
        'clock_offset_ms': 0,
        'ro_mask': 0,
      },
      where: 'id = 1',
    );

    // THE SHOP'S DEVICES and their keys: the live ones, row for row (with
    // the triggers standing still — they are what every device holds).
    await txn.delete('devices');
    for (final row in seat.devices) {
      await txn.insert('devices', row);
    }
    await txn.delete('sync_peers');
    for (final row in seat.peers) {
      await txn.insert('sync_peers', row);
    }

    // NUMBERS ARE NEVER GIVEN TWICE: every counter at the higher of the two.
    final restored = {
      for (final row in await txn.query('counters'))
        row['name']! as String: (row['value'] as int?) ?? 0,
    };
    for (final MapEntry(key: name, value: live) in seat.counters.entries) {
      if (name == SyncRepository.floorCounter) continue;
      final there = restored[name];
      if (there == null) {
        await txn.insert('counters', {'name': name, 'value': live});
      } else if (live > there) {
        await txn.update(
          'counters',
          {'value': live},
          where: 'name = ?',
          whereArgs: [name],
        );
      }
    }
    // The change log goes on above the live log: everything up to there
    // is gone (the floor), and no position a device knew names a new line.
    final seq = await txn.rawQuery(
      "SELECT seq FROM sqlite_sequence WHERE name = 'change_log'",
    );
    final current = seq.isEmpty ? 0 : (seq.first['seq'] as int?) ?? 0;
    final head = seat.logHead > current ? seat.logHead : current;
    if (seq.isEmpty) {
      await txn.insert('sqlite_sequence', {'name': 'change_log', 'seq': head});
    } else {
      await txn.rawUpdate(
        "UPDATE sqlite_sequence SET seq = ? WHERE name = 'change_log'",
        [head],
      );
    }
    final floor = await txn.update(
      'counters',
      {'value': head},
      where: 'name = ?',
      whereArgs: [SyncRepository.floorCounter],
    );
    if (floor == 0) {
      await txn.insert(
        'counters',
        {'name': SyncRepository.floorCounter, 'value': head},
      );
    }

    // What decides about devices and cards stays; the rest went with
    // `adoptIdentity`.
    final store = SyncStore(txn);
    for (final MapEntry(:key, :value) in seat.kept.entries) {
      await store.write(key, value);
    }

    // EVERY DEVICE RECONCILES; no card until they have.
    final epoch = await Reconcile.raiseEpoch(txn, above: seat.epoch);
    final awaited = await Reconcile.awaited(txn);
    if (awaited.isNotEmpty) await store.write(guardKey, epoch);

    await AuditRepository(txn).log(
      AuditAction.hubRestore,
      entityType: 'backup',
      details: {
        'backup_at': backupAt.toUtc().millisecondsSinceEpoch,
        'epoch': epoch,
        'devices': awaited.length,
      },
    );
    await SyncSchema.fill(txn, 'audit_log', deviceNo: seat.deviceNo, at: now);
    await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
    return epoch;
  }

  // ---- The card guard ------------------------------------------------------

  /// MAIN DEVICE: the names of the devices card codes wait for — empty
  /// when they wait for nobody (no restore, or every active device has
  /// reconciled since: the guard ends by itself then).
  static Future<List<String>> cardsAwaited(DatabaseExecutor db) async {
    final store = SyncStore(db);
    if (await store.read(guardKey) == null) return const [];
    final awaited = await Reconcile.awaited(db);
    if (awaited.isEmpty) return const [];
    final rows = await db.rawQuery(
      'SELECT device_no, name FROM devices WHERE device_no IN '
      '(${List.filled(awaited.length, '?').join(', ')}) ORDER BY device_no',
      awaited,
    );
    return [
      for (final row in rows)
        (row['name'] as String?)?.isNotEmpty == true
            ? row['name']! as String
            : '${row['device_no']}',
    ];
  }

  /// [cardsAwaited], ending the guard when nobody is awaited any more (in
  /// the caller's transaction). Throws [CardsAwaitedException] while it
  /// stands. Nothing on a device that never restored.
  static Future<void> checkCards(DatabaseExecutor db) async {
    final store = SyncStore(db);
    if (await store.read(guardKey) == null) return;
    final names = await cardsAwaited(db);
    if (names.isEmpty) {
      await store.write(guardKey, null);
      return;
    }
    throw CardsAwaitedException(names);
  }

  /// For the warning before a restore on the main device: the other active
  /// devices, each with when it last synced (null = never).
  static Future<List<({String name, DateTime? at})>> witnesses(
    Database live,
  ) async =>
      [
        for (final device in await DeviceRepository(live).devices())
          if (!device.isHub && device.isActive)
            (name: device.name, at: _later(device.lastSyncAt, device.lastSeenAt)),
      ];

  static DateTime? _later(DateTime? a, DateTime? b) =>
      a == null ? b : (b == null || a.isAfter(b) ? a : b);
}
