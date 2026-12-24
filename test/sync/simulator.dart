import 'dart:async';
import 'dart:convert';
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
import 'package:souqi/data/sync/reconcile.dart';
import 'package:souqi/data/sync/shop_joiner.dart';
import 'package:souqi/data/sync/sync_applier.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_spec.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/quick_database.dart';

/// SEVERAL DEVICES OF ONE SHOP IN ONE PROCESS.
///
/// Every device is a REAL database file (the app's own schema, triggers and
/// migrations) in its own folder; the devices talk through the app's own
/// sessions ([HubSession], [ClientSession], [JoinSession], [ShopJoiner])
/// over a [MemoryLink] instead of a socket. Nothing here is a model of the
/// sync: it is the sync, minus the network — which is why a failure found
/// here is a failure of the app.
///
/// A link can be CUT at any message of either side ([Sim.sync]'s `cutAfter`,
/// `cutClientAfter`, `cutHubBefore`), a device can be closed and opened
/// again ([SimDevice.restart] — the app killed), a device's clock can be
/// wrong ([SimDevice.clockSkew]), and [canonical] says what a device holds
/// in a form two devices can be compared in (links as uuids, never ids).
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

  /// Every message the main device sends, just before it goes: to whom (the
  /// phone's name) and what (app 2.0.7: `FieldSim` reads along).
  void Function(String to, SyncMessage message)? onHubSends;

  /// Before every connection of a client ([sync]).
  Future<void> Function(SimDevice client)? beforeSync;

  static const String appVersion = '1.4.3+11';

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

  /// A shop whose devices are database FILES made earlier — by an older
  /// version of the app: each is copied into the simulator and opened by
  /// this version (nothing else is done to it; `SimDevice.restart` is the
  /// app's start).
  static Future<Sim> adopt({
    required File hub,
    required Map<String, File> clients,
    int seed = 1,
  }) async {
    final root = await Directory.systemTemp.createTemp('souqi-sim-');
    final sim = Sim._(root, Random(seed));
    Future<SimDevice> take(String name, File file) async {
      final dir = Directory(p.join(root.path, name, 'databases'));
      await dir.create(recursive: true);
      await file.copy(p.join(dir.path, AppDatabase.fileName));
      return SimDevice.open(sim, name);
    }

    sim.hub = await take('hub', hub);
    for (final MapEntry(key: name, value: file) in clients.entries) {
      sim.clients.add(await take(name, file));
    }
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
        factory: quickDatabaseFactory,
        workDir: () async => Directory(p.join(root.path, 'hub', 'work')),
        maxDevices: () async => maxDevices,
        shopName: () async => 'Sim shop',
        approve: (request) async => approve,
        // The Hub's own key for card codes (app 1.4.2): what it tells a
        // device the secrets of its codes with.
        codeCipher: hub.cipher,
      );

  /// A new phone (standalone, with whatever [before] writes into it) joins
  /// the shop through the app's own join. Returns the device as a client.
  Future<SimDevice> join(
    String name, {
    Future<void> Function(SimDevice device)? before,
    void Function(String step)? fault,
    void Function(MemoryLink client, MemoryLink hub)? onLink,
    // The new phone REPLACES that device (app 1.4.3, "Replace with a new
    // phone").
    int? replaces,
    // A distributor's phone (app 2.0.7); null = what it was before.
    bool? field,
  }) async {
    final device = await SimDevice.open(this, name);
    await SyncRepository(device.db).setDeviceName(name);
    await before?.call(device);
    final (clientEnd, hubEnd) = MemoryLink.pair();
    hubEnd.onSend = (message) => onHubSends?.call(name, message);
    onLink?.call(clientEnd, hubEnd);
    final serving = HubSession(
      db: hub.db,
      link: hubEnd,
      host: host,
      replaces: replaces,
      field: () => field,
    ).run();
    try {
      final identity = (await SyncRepository(device.db).identity())!;
      final joined = await ShopJoiner(
        factory: quickDatabaseFactory,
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

  /// ONE CONNECTION of [client] to the Hub: it sends up what it has made,
  /// pulls until it has everything (then the connection is closed) — or
  /// until the link is cut: after [cutAfter] messages sent by the Hub,
  /// after [cutClientAfter] messages sent by the client, or just BEFORE a
  /// message of the Hub's that [cutHubBefore] says yes to (the Hub did the
  /// work; the client never hears of it). Returns what happened.
  ///
  /// [asks]: questions the client asks the Hub once it has everything (app
  /// 1.4.2: its number prefix, the right to correct a paper) — each one's
  /// `answer` completes before this returns, with an error when the link
  /// was cut first.
  Future<SimSync> sync(
    SimDevice client, {
    int? cutAfter,
    int? cutClientAfter,
    bool Function(SyncMessage message)? cutHubBefore,
    // Just BEFORE a message of the client's that this says yes to (the Hub
    // never gets it) — app 1.4.3.
    bool Function(SyncMessage message)? cutClientBefore,
    List<SyncAsk> asks = const [],
    bool check = false,
  }) async {
    for (final ask in asks) {
      // An answer nobody waits for must not fail the test by itself.
      ask.answer.ignore();
    }
    await beforeSync?.call(client);
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final result = SimSync();
    hubEnd.onSend = (message) {
      if ((cutAfter != null && hubEnd.sent >= cutAfter) ||
          (cutHubBefore != null && cutHubBefore(message))) {
        result.cut = true;
        hubEnd.cut();
        return;
      }
      onHubSends?.call(client.name, message);
    };
    if (cutClientAfter != null || cutClientBefore != null) {
      clientEnd.onSend = (message) {
        if ((cutClientAfter != null && clientEnd.sent >= cutClientAfter) ||
            (cutClientBefore != null && cutClientBefore(message))) {
          result.cut = true;
          clientEnd.cut();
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
      pushLimit: client.pushLimit,
      codeCipher: client.cipher,
      asks: asks,
      now: () => DateTime.now().add(client.clockSkew),
      events: ClientEvents(
        onPushed: (rows, left) {
          result.pushBatches++;
          result.pushed += rows;
        },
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
        // A reconcile (app 1.4.3) that got through, and what it did.
        onReconciled: (r) => result.reconciled = r,
      ),
    );
    // [check]: the person asked for "check everything against the main
    // device" — it runs once this device's own work is up.
    if (check) session.checkEverything().ignore();
    try {
      await session.run();
    } on SyncRefusedException catch (refusal) {
      result.refused = refusal.reason;
      // A removed device (app 1.4.3): what the refusal says of its hand-in.
      result.handedIn = refusal.details['handed_in'] == 1;
      result.refusal = refusal.details;
    }
    clientEnd.cut();
    await serving;
    result.hubMessages = hubEnd.sent;
    result.clientMessages = clientEnd.sent;
    if (result.waiting > 0) {
      result.stuck = [
        for (final row in await SyncStore(client.db).pending())
          '${SyncSchema.tableOf(row['t']! as int)} @${row['s']}: '
              '${row['why']}',
      ];
    }
    return result;
  }

  /// "THE MAIN DEVICE IS NOW AT EPOCH + 1" (app 1.4.3) — the blunt way to
  /// force what a promote, a move or a restore of the main device does to
  /// the sync: every device's position stops meaning anything in the main
  /// device's log, and each one RECONCILES at its next connection
  /// (`Reconcile.raiseEpoch` is what those call). Nothing else is touched —
  /// put the main device's rows where the test wants them first. Returns the
  /// new epoch.
  Future<int> raiseEpoch() =>
      hub.db.transaction((txn) => Reconcile.raiseEpoch(txn));

  /// What [client] would send to the Hub next — read, not sent.
  Future<PushBatch> nextBatch(SimDevice client) =>
      SyncOutbox(client.db).read(limit: client.pushLimit);

  /// Hands [batch] to the Hub the way a message of [client]'s would arrive
  /// (through JSON, as on the wire) — for a batch that arrives twice, late,
  /// or out of order. The client is NOT told the answer.
  Future<PushResult> deliver(SimDevice client, PushBatch batch) async =>
      SyncReceiver(hub.db).receive(
        (await client.identity()).deviceNo,
        PushBatch.fromJson(
          (jsonDecode(jsonEncode(batch.toJson())) as Map)
              .cast<String, Object?>(),
        ),
      );

  /// One connection on which [client] asks the Hub [what] (see
  /// `SyncAsk`). The answer; null when the Hub could not be asked (the
  /// device was refused, the link ended).
  Future<Map<String, Object?>?> ask(
    SimDevice client,
    String what, [
    Map<String, Object?> payload = const {},
    bool pullAfter = false,
  ]) async {
    final question = SyncAsk(what, payload, pullAfter);
    await sync(client, asks: [question]);
    try {
      return await question.answer;
    } on Object {
      return null;
    }
  }

  /// [sync] again and again, each connection cut after a random number of
  /// messages (of the Hub's or of the client's), until one gets through. A connection that makes no progress
  /// at all is not repeated forever: after [patience] of them the next one
  /// is not cut.
  Future<SimSync> syncThroughCuts(SimDevice client, {int patience = 40}) async {
    final total = SimSync();
    for (var attempt = 0;; attempt++) {
      final cut = attempt >= patience ? null : 1 + random.nextInt(6);
      final clientSide = random.nextBool();
      final part = await sync(
        client,
        cutAfter: clientSide ? null : cut,
        cutClientAfter: clientSide ? cut : null,
      );
      total.batches += part.batches;
      total.changed += part.changed;
      total.pushed += part.pushed;
      total.pushBatches += part.pushBatches;
      total.connections++;
      if (part.refused != null) {
        total.refused = part.refused;
        total.handedIn = part.handedIn;
        total.refusal = part.refusal;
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

  /// Rows of the client's own the Hub acknowledged, and in how many
  /// batches.
  int pushed = 0;
  int pushBatches = 0;
  int waiting = 0;
  bool caughtUp = false;
  bool cut = false;
  SyncRefusal? refused;

  /// A REMOVED DEVICE (app 1.4.3): the main device has everything it had
  /// not sent and has retired it ([refused] is `revoked` then, as for every
  /// removed device). [refusal]: what the refusal said.
  bool handedIn = false;
  Map<String, Object?> refusal = const {};

  /// The device RECONCILED on this connection (app 1.4.3) and got through:
  /// what that did. Null = no reconcile ran to its end.
  ReconcileResult? reconciled;

  /// How many messages each side sent on the (last) connection.
  int hubMessages = 0;
  int clientMessages = 0;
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

  /// This phone's own key for card codes — no two phones share one.
  late final CodeCipher cipher = CodeCipher(keys);

  /// How many rows this device asks for at a time (small in tests, so that
  /// a pull has many batches to be cut between).
  int batchLimit = 7;

  /// …and how many of its own it sends up at a time.
  int pushLimit = 5;

  /// How far this phone's clock is from the true time (the Hub's, in the
  /// simulator): a connection measures it, and the stamps the phone writes
  /// afterwards are corrected by it.
  Duration clockSkew = Duration.zero;

  Database get db => database.db;

  static Future<SimDevice> open(Sim sim, String name) async {
    final dir = Directory(p.join(sim.root.path, name, 'databases'));
    await dir.create(recursive: true);
    final path = p.join(dir.path, AppDatabase.fileName);
    final database =
        await AppDatabase.open(factory: quickDatabaseFactory, path: path);
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => sim.random.nextInt(256)),
    );
    return SimDevice._(sim, name, path, database, key);
  }

  /// The app is killed and started again (what `AppStart.load` does to the
  /// database at a start is done here too).
  Future<void> restart() async {
    await database.close();
    database = await AppDatabase.open(factory: quickDatabaseFactory, path: path);
    await SyncRepository(db).adoptVersion();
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

/// The rows of the SHOP as every device must hold them once it has sent
/// and taken everything: everything but the settings that stay on a
/// device. (App 1.4a left a client's own documents out — they stayed on
/// it. They are the shop's now.)
Future<Map<String, Map<String, Map<String, Object?>>>> shopRows(
  SimDevice device,
) async {
  final local = {
    for (final row in await device.db.query('local_setting_keys'))
      row['key']! as String,
  };
  return canonical(
    device.db,
    where: (table, row) =>
        table != 'settings' || !local.contains(row['key']),
  );
}

/// Applies [batch] on [device] as if it had not been applied: the cursor is
/// put back first. Returns what the second application changed (which must
/// be nothing).
Future<ApplyResult> applyAgain(SimDevice device, dynamic batch) async {
  await SyncStore(device.db).write(SyncStore.cursor, batch.from as int);
  return SyncApplier(device.db).apply(batch);
}
