import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../../core/sync/link.dart';
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'shop_copy.dart';
import 'sync_applier.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'sync_store.dart';

/// The messages of a link, one at a time.
class _Inbox {
  _Inbox(SyncLink link) : _iterator = StreamIterator(link.messages);

  final StreamIterator<SyncMessage> _iterator;

  /// The next message; throws [SyncLinkClosed] when the link ends first.
  /// A `refused` / `pairRefuse` becomes a [SyncRefusedException], pings are
  /// answered by the link itself or skipped here.
  Future<SyncMessage> next() async {
    while (true) {
      final bool has;
      try {
        has = await _iterator.moveNext();
      } on Object catch (error) {
        throw SyncLinkClosed('$error');
      }
      if (!has) throw const SyncLinkClosed('ended');
      final message = _iterator.current;
      switch (message.type) {
        case SyncMessageType.ping || SyncMessageType.pong:
          continue;
        case SyncMessageType.refused || SyncMessageType.pairRefuse:
          final json = message.json;
          throw SyncRefusedException(SyncRefusal.parse(json['reason']), json);
        default:
          return message;
      }
    }
  }

  Future<SyncMessage> expect(int type) async {
    final message = await next();
    if (message.type != type) {
      throw SyncRefusedException(
        SyncRefusal.protocol,
        {'expected': type, 'got': message.type},
      );
    }
    return message;
  }

  Future<void> cancel() => _iterator.cancel();
}

/// A NEW DEVICE'S SIDE OF BEING ADDED TO A SHOP, on a pairing link (opened
/// with the one-time secret of the Hub's QR code).
///
/// 1. [request]: asks; the Hub's owner says yes on the Hub's screen.
/// 2. [fetchCopy]: takes the whole shop as a file.
/// — the caller makes the file this device's database and swaps it in —
/// 3. [done]: tells the Hub the copy is in place. Only then is this device
///    a device of the shop on the Hub; a link that ends before leaves the
///    Hub as it was.
class JoinSession {
  JoinSession(this.link) : _inbox = _Inbox(link);

  final SyncLink link;
  final _Inbox _inbox;

  /// Throws [SyncRefusedException] (full, declined, version…) or
  /// [SyncLinkClosed].
  Future<PairGrant> request(PairRequest request) async {
    await link.send(
      SyncMessage.json(SyncMessageType.pairRequest, request.toJson()),
    );
    final answer = await _inbox.expect(SyncMessageType.pairAccept);
    return PairGrant.fromJson(answer.json);
  }

  /// Writes the Hub's copy of the shop to [path]. [onProgress] hears how
  /// many of how many bytes have arrived.
  Future<ShopCopyInfo> fetchCopy(
    String path, {
    void Function(int received, int total)? onProgress,
  }) async {
    await link.send(SyncMessage.empty(SyncMessageType.snapshotRequest));
    final begin = await _inbox.expect(SyncMessageType.snapshotBegin);
    final info = ShopCopyInfo.fromJson(begin.json, path);
    final file = File(path);
    await file.parent.create(recursive: true);
    final sink = file.openWrite();
    var received = 0;
    try {
      while (true) {
        final message = await _inbox.next();
        if (message.type == SyncMessageType.snapshotEnd) break;
        if (message.type != SyncMessageType.snapshotChunk) {
          throw const SyncRefusedException(SyncRefusal.protocol);
        }
        sink.add(message.payload);
        received += message.payload.length;
        if (received > info.size) {
          throw const ShopCopyException('longer than announced');
        }
        onProgress?.call(received, info.size);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received != info.size) throw const ShopCopyException('size');
    return info;
  }

  /// The copy is in place: the Hub keeps this device.
  Future<void> done() async {
    await link.send(SyncMessage.empty(SyncMessageType.pairDone));
    try {
      await _inbox.expect(SyncMessageType.bye);
    } on SyncLinkClosed {
      // The Hub heard it, or the next connection will tell.
    }
    await close();
  }

  Future<void> close() async {
    await _inbox.cancel();
    await link.close();
  }
}

/// What a [ClientSession] tells the app while it runs.
class ClientEvents {
  const ClientEvents({this.onGreeted, this.onApplied, this.onCaughtUp});

  /// The Hub accepted this device ([hubName], and the Hub's clock minus
  /// this device's in milliseconds).
  final void Function(String hubName, int clockOffsetMs)? onGreeted;

  /// A batch of the Hub's rows was written.
  final void Function(ApplyResult result)? onApplied;

  /// This device has everything the Hub has. [waiting] rows could not be
  /// applied (0 unless something is wrong).
  final void Function(int waiting)? onCaughtUp;
}

/// A CLIENT'S SIDE OF ONE CONNECTION TO ITS HUB (app 1.4a: pull only).
///
/// Says who it is, then asks for "everything after N" until it has
/// everything, then waits for the Hub to say that there is more. N is this
/// device's position in the Hub's log (`SyncStore.cursor`), moved only in
/// the transaction that wrote the rows — so a connection may end anywhere:
/// the next one asks from the right place.
class ClientSession {
  ClientSession({
    required this.db,
    required this.link,
    required this.appVersion,
    this.events = const ClientEvents(),
    this.batchLimit = SyncReader.defaultLimit,
    this.now = DateTime.now,
  }) : _applier = SyncApplier(db);

  final Database db;
  final SyncLink link;
  final String appVersion;
  final ClientEvents events;
  final int batchLimit;
  final DateTime Function() now;

  final SyncApplier _applier;

  /// A clock that differs from the Hub's by less than this is left alone
  /// (the measurement itself is not better than that).
  static const int clockTolerance = 2000;

  /// Runs until the link ends. Throws [SyncRefusedException] when the Hub
  /// will not talk to this device; ends normally ([SyncLinkClosed] is
  /// swallowed) when the connection drops.
  Future<void> run() async {
    final inbox = _Inbox(link);
    try {
      final identity = await SyncRepository(db).identity();
      if (identity == null || identity.role != DeviceRole.client) return;
      final store = SyncStore(db);
      await link.send(
        SyncMessage.json(SyncMessageType.hello, {
          'v': SyncProtocol.version,
          'shop': SyncSchema.uuidText(identity.shopId),
          'no': identity.deviceNo,
          'install': identity.deviceId,
          'name': identity.deviceName,
          'app': appVersion,
          'schema': AppDatabase.schemaVersion,
          'cursor': await store.readInt(SyncStore.cursor),
        }),
      );
      final ok = (await inbox.expect(SyncMessageType.helloOk)).json;
      final offset = await _setClock(ok['time'] as int?);
      final seenAt = now().toUtc().millisecondsSinceEpoch;
      await store.write(SyncStore.lastSeenAt, seenAt);
      final hubName = ok['name'] as String?;
      if (hubName != null) await store.write(SyncStore.hubName, hubName);
      events.onGreeted?.call(hubName ?? '', offset);

      var head = (ok['head'] as int?) ?? 0;
      while (true) {
        // Pull until this device has everything…
        while (true) {
          final cursor = await store.readInt(SyncStore.cursor);
          await link.send(
            SyncMessage.json(
              SyncMessageType.pull,
              {'after': cursor, 'max': batchLimit},
            ),
          );
          final batch = SyncBatch.fromJson((await _rows(inbox)).json);
          final result = await _applier.apply(batch);
          head = batch.head;
          if (result.accepted) {
            await store.write(
              SyncStore.lastSyncAt,
              now().toUtc().millisecondsSinceEpoch,
            );
            events.onApplied?.call(result);
          }
          if (batch.reachesHead && result.accepted) {
            events.onCaughtUp?.call(result.waiting);
            break;
          }
        }
        // …then wait until the Hub says there is more.
        while (true) {
          final message = await inbox.next();
          if (message.type != SyncMessageType.notify) continue;
          final newHead = (message.json['head'] as int?) ?? 0;
          if (newHead > head) break;
        }
      }
    } on SyncLinkClosed {
      // The connection dropped; the caller connects again.
    } finally {
      await inbox.cancel();
      await link.close();
    }
  }

  /// The answer to a pull.
  static Future<SyncMessage> _rows(_Inbox inbox) async {
    while (true) {
      final message = await inbox.next();
      if (message.type == SyncMessageType.rows) return message;
      // A "there is more" that crossed our question.
      if (message.type == SyncMessageType.notify) continue;
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
  }

  /// SHOP TIME: what the Hub's clock shows minus what this device's shows,
  /// kept in `local_state.clock_offset_ms` — every stamp this device
  /// writes from now on is in the Hub's time.
  Future<int> _setClock(int? hubTime) async {
    if (hubTime == null) return 0;
    final measured = hubTime - now().toUtc().millisecondsSinceEpoch;
    final rows = await db.query(
      'local_state',
      columns: ['clock_offset_ms'],
      where: 'id = 1',
      limit: 1,
    );
    final stored = rows.isEmpty
        ? 0
        : (rows.first['clock_offset_ms'] as int?) ?? 0;
    final wanted = measured.abs() < clockTolerance ? 0 : measured;
    if ((wanted - stored).abs() < clockTolerance) return stored;
    await db.update(
      'local_state',
      {'clock_offset_ms': wanted},
      where: 'id = 1',
    );
    return wanted;
  }
}
