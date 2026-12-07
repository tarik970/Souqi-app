import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/db/app_database.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SEVERAL DEVICES OF ONE SHOP IN ONE PROCESS.
///
/// Every device is a REAL database file (the app's own schema, triggers and
/// migrations) in its own folder; the devices talk through the app's own
/// sessions ([HubSession], [ClientSession], [JoinSession], [ShopJoiner])
/// over a [MemoryLink] instead of a socket. Nothing here is a model of the
/// sync: it is the sync, minus the network — which is why a failure found
/// here is a failure of the app.
///
/// A link can be CUT at any message ([Sim.sync]'s `cutAfter`), a device can
/// be closed and opened again ([SimDevice.restart] — the app killed), and
/// [canonical] says what a device holds in a form two devices can be
/// compared in (links as uuids, never ids).
class Sim {
  Sim._(this.root, this.random);

  final Directory root;
  final Random random;

  late SimDevice hub;
  final List<SimDevice> clients = [];

  /// How many devices the Hub's licence allows.
  int maxDevices = 5;

  /// What the Hub's owner answers to "add this device?".
  bool approve = true;

  static const String appVersion = '1.4.0+8';

  /// A shop with a Hub (device 0) and no client yet.
  static Future<Sim> open({int seed = 1}) async {
    final root = await Directory.systemTemp.createTemp('souqi-sim-');
    final sim = Sim._(root, Random(seed));
    sim.hub = await SimDevice.open(sim, 'hub');
    await SyncRepository(sim.hub.db).setDeviceName('Main');
    await DeviceRepository(sim.hub.db).becomeHub(
      publicKey: sim.hub.publicKey,
      appVersion: appVersion,
      model: 'sim',
      random: sim.random,
    );
    return sim;
  }

  Future<void> close() async {
    for (final device in [hub, ...clients]) {
      await device.close();
    }
    try {
      await root.delete(recursive: true);
    } on FileSystemException {
      // Windows may still hold a handle for a moment.
    }
  }

  HubHost get host => HubHost(
        appVersion: appVersion,
        factory: databaseFactoryFfi,
        workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
        maxDevices: () async => maxDevices,
        shopName: () async => 'Sim shop',
        approve: (request) async => approve,
      );

  /// A new phone (standalone, with whatever [before] writes into it) joins
  /// the shop through the app's own join. Returns the device as a client.
  Future<SimDevice> join(
    String name, {
    Future<void> Function(SimDevice device)? before,
    void Function(String step)? fault,
    void Function(MemoryLink client, MemoryLink hub)? onLink,
  }) async {
    final device = await SimDevice.open(this, name);
    await SyncRepository(device.db).setDeviceName(name);
    await before?.call(device);
    final (clientEnd, hubEnd) = MemoryLink.pair();
    onLink?.call(clientEnd, hubEnd);
    final serving =
        HubSession(db: hub.db, link: hubEnd, host: host).run();
    try {
      final identity = (await SyncRepository(device.db).identity())!;
      final joined = await ShopJoiner(
        factory: databaseFactoryFfi,
        keys: device.keys,
      ).join(
        live: device.database,
        closeLive: device.database.close,
        session: JoinSession(clientEnd),
        request: PairRequest(
          installId: identity.deviceId,
          name: name,
          publicKey: device.publicKey,
          appVersion: appVersion,
          schemaVersion: AppDatabase.schemaVersion,
          model: 'sim',
        ),
        hubAddress: '192.168.1.2:48621',
        backupName: 'souqi-backup-test.souqi',
        fault: fault,
      );
      device.database = joined.database;
      clients.add(device);
      return device;
    } on Object {
      // The phone stays what it was; the test may look at it.
      if (!clients.contains(device)) strays.add(device);
      rethrow;
    } finally {
      clientEnd.cut();
      await serving;
    }
  }

  /// Phones whose join failed.
  final List<SimDevice> strays = [];

  /// ONE CONNECTION of [client] to the Hub: it pulls until it has
  /// everything (then the connection is closed), or until the link is cut
  /// — after [cutAfter] messages sent by the Hub when given. Returns what
  /// the client applied.
  Future<SimSync> sync(SimDevice client, {int? cutAfter}) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final result = SimSync();
    if (cutAfter != null) {
      hubEnd.onSend = (_) {
        if (hubEnd.sent >= cutAfter) {
          result.cut = true;
          hubEnd.cut();
        }
      };
    }
    final identity = (await SyncRepository(client.db).identity())!;
    final hubSession = HubSession(
      db: hub.db,
      link: hubEnd,
      host: host,
      peerDeviceNo: identity.deviceNo,
      peerAddress: '192.168.1.3',
    );
    final serving = hubSession.run();
    final session = ClientSession(
      db: client.db,
      link: clientEnd,
      appVersion: appVersion,
      batchLimit: client.batchLimit,
      events: ClientEvents(
        onApplied: (r) {
          result.batches++;
          result.changed += r.changed;
          result.tables.addAll(r.tables);
        },
        onCaughtUp: (waiting) {
          result.caughtUp = true;
          result.waiting = waiting;
          clientEnd.cut();
        },
      ),
    );
    try {
      await session.run();
    } on SyncRefusedException catch (refusal) {
      result.refused = refusal.reason;
    }
    clientEnd.cut();
    await serving;
    if (result.waiting > 0) {
      result.stuck = [
        for (final row in await SyncStore(client.db).pending())
          '${SyncSchema.tableOf(row['t']! as int)} @${row['s']}: '
              '${row['why']}',
      ];
    }
    return result;
  }

  /// [sync] again and again, each connection cut after a random number of
  /// messages, until one gets through. A connection that makes no progress
  /// at all is not repeated forever: after [patience] of them the next one
  /// is not cut.
  Future<SimSync> syncThroughCuts(SimDevice client, {int patience = 40}) async {
    final total = SimSync();
    for (var attempt = 0;; attempt++) {
      final part = await sync(
        client,
        cutAfter: attempt >= patience ? null : 1 + random.nextInt(6),
      );
      total.batches += part.batches;
      total.changed += part.changed;
      total.connections++;
      if (part.refused != null) {
        total.refused = part.refused;
        return total;
      }
      if (part.caughtUp) {
        total.caughtUp = true;
        total.waiting = part.waiting;
        total.stuck = part.stuck;
        return total;
      }
    }
  }
}

/// What one or several connections did.
class SimSync {
  int connections = 1;
  int batches = 0;
  int changed = 0;
  int waiting = 0;
  bool caughtUp = false;
  bool cut = false;
  SyncRefusal? refused;
  final Set<String> tables = {};

  /// The rows that wait, each with why (empty unless [waiting] > 0).
  List<String> stuck = const [];
}

/// One phone.
class SimDevice {
  SimDevice._(this.sim, this.name, this.path, this.database, this.publicKey);

  final Sim sim;
  final String name;
  final String path;
  AppDatabase database;
  final Uint8List publicKey;
  final InMemoryKeyStore keys = InMemoryKeyStore();

  /// How many rows this device asks for at a time (small in tests, so that
  /// a pull has many batches to be cut between).
  int batchLimit = 7;

  Database get db => database.db;

  static Future<SimDevice> open(Sim sim, String name) async {
    final dir = Directory(p.join(sim.root.path, name, 'databases'));
    await dir.create(recursive: true);
    final path = p.join(dir.path, AppDatabase.fileName);
    final database =
        await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => sim.random.nextInt(256)),
    );
    return SimDevice._(sim, name, path, database, key);
  }

  /// The app is killed and started again.
  Future<void> restart() async {
    await database.close();
    database = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
  }

  Future<void> close() async {
    try {
      await database.close();
    } on Object {
      // Already closed by a swap.
    }
  }

  Future<DeviceIdentity> identity() async =>
      (await SyncRepository(db).identity())!;

  Future<int> cursor() => SyncStore(db).readInt(SyncStore.cursor);
}

/// WHAT A DEVICE HOLDS, COMPARABLE ACROSS DEVICES: table → uuid (hex) →
/// the row, with every link column as the uuid of the row it points at and
/// without `id`. Written independently of the reader the app syncs with
/// (`SyncReader`), on purpose.
///
/// [onlyDevices]: only rows last written by these device numbers (a
/// client also holds its own sales, which the Hub does not have in 1.4a).
Future<Map<String, Map<String, Map<String, Object?>>>> canonical(
  Database db, {
  Set<String> skipTables = const {},
  bool Function(String table, Map<String, Object?> row)? where,
}) async {
  final out = <String, Map<String, Map<String, Object?>>>{};
  final uuidOf = <String, Map<int, String>>{};
  Future<Map<int, String>> ids(String table) async => uuidOf[table] ??= {
        for (final row in await db.rawQuery('SELECT id, uuid FROM "$table"'))
          row['id']! as int: SyncSchema.uuidText(row['uuid']),
      };
  for (final table in SyncSchema.tables) {
    if (skipTables.contains(table)) continue;
    final references = SyncSpec.referencesOf(table);
    final rows = <String, Map<String, Object?>>{};
    for (final raw in await db.query(table)) {
      if (where != null && !where(table, raw)) continue;
      final row = <String, Object?>{};
      for (final MapEntry(key: column, :value) in raw.entries) {
        if (column == 'uuid') continue;
        if (column == 'id' && !SyncSpec.sharedIdTables.contains(table)) {
          continue;
        }
        var parent = references[column];
        if (table == 'audit_log' && column == SyncSpec.auditEntityColumn) {
          parent = SyncSpec.auditEntityTables[raw['entity_type']];
          if (parent == null) {
            row[column] = null;
            continue;
          }
        }
        if (parent == null) {
          row[column] = value is Uint8List ? SyncSchema.uuidText(value) : value;
        } else if (value == null) {
          row[column] = null;
        } else {
          final zero = SyncSpec.zeroIsNone[table]?.contains(column) ?? false;
          row[column] = (await ids(parent))[value] ?? (zero ? 0 : null);
        }
      }
      rows[SyncSchema.uuidText(raw['uuid'])] = row;
    }
    out[table] = rows;
  }
  return out;
}

/// The rows of the SHOP as a client must hold them: everything but the
/// settings that stay on a device, and (on a client) its own documents.
Future<Map<String, Map<String, Map<String, Object?>>>> shopRows(
  SimDevice device,
) async {
  final local = {
    for (final row in await device.db.query('local_setting_keys'))
      row['key']! as String,
  };
  final identity = await device.identity();
  final own = '${identity.deviceNo}';
  final isClient = identity.role == DeviceRole.client;
  return canonical(
    device.db,
    where: (table, row) {
      if (table == 'settings') return !local.contains(row['key']);
      if (isClient && SyncSchema.clientWritable.contains(table)) {
        return row['device_id'] != own;
      }
      return true;
    },
  );
}

/// Applies [batch] on [device] as if it had not been applied: the cursor is
/// put back first. Returns what the second application changed (which must
/// be nothing).
Future<ApplyResult> applyAgain(SimDevice device, dynamic batch) async {
  await SyncStore(device.db).write(SyncStore.cursor, batch.from as int);
  return SyncApplier(device.db).apply(batch);
}
