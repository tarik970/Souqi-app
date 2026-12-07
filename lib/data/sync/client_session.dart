import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../../core/sync/link.dart';
import '../db/app_database.dart';
import '../db/sync_schema.dart';
import '../repositories/sync_repository.dart';
import 'shop_copy.dart';
import 'sync_applier.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_reader.dart';
import 'sync_store.dart';

/// The messages of a link, one at a time.
class _Inbox {
  _Inbox(SyncLink link) : _iterator = StreamIterator(link.messages);

  final StreamIterator<SyncMessage> _iterator;

  /// The read that is under way, or done and not taken yet. ONE AT A TIME:
  /// a caller that stopped waiting ([nextWithin]) leaves it for the next
  /// call — a second read beside it would be refused by the stream, and
  /// the message the first one then gets would be nobody's.
  Future<SyncMessage>? _reading;

  /// The next message; throws [SyncLinkClosed] when the link ends first.
  /// A `refused` / `pairRefuse` becomes a [SyncRefusedException], pings are
  /// answered by the link itself or skipped here.
  Future<SyncMessage> next() async {
    final reading = _reading ??= _read()..ignore();
    try {
      return await reading;
    } finally {
      _reading = null;
    }
  }

  /// The next message, or null when none arrives within [wait] — it then
  /// stays for the next call of this or of [next].
  Future<SyncMessage?> nextWithin(Duration wait) async {
    final reading = _reading ??= _read()..ignore();
    final timer = Completer<SyncMessage?>();
    final clock = Timer(wait, () => timer.complete(null));
    try {
      final message = await Future.any<SyncMessage?>([reading, timer.future]);
      if (message != null) _reading = null;
      return message;
    } on Object {
      // The link ended: said to this caller, and not kept for another.
      _reading = null;
      rethrow;
    } finally {
      clock.cancel();
    }
  }

  Future<SyncMessage> _read() async {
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
  const ClientEvents({
    this.onGreeted,
    this.onApplied,
    this.onPushed,
    this.onCaughtUp,
  });

  /// The Hub accepted this device ([hubName], and the Hub's clock minus
  /// this device's in milliseconds).
  final void Function(String hubName, int clockOffsetMs)? onGreeted;

  /// A batch of the Hub's rows was written.
  final void Function(ApplyResult result)? onApplied;

  /// The Hub acknowledged a batch of this device's own rows ([rows] of
  /// them); [left] records still wait.
  final void Function(int rows, int left)? onPushed;

  /// The Hub has everything this device made, and this device has
  /// everything the Hub has. [waiting] rows of the Hub's could not be
  /// applied (0 unless something is wrong).
  final void Function(int waiting)? onCaughtUp;
}

/// A CLIENT'S SIDE OF ONE CONNECTION TO ITS HUB (app 1.4b: its own work
/// goes up, the shop comes down).
///
/// Says who it is. Then, again and again:
/// 1. UP: sends what it has made and the Hub has not acknowledged, a batch
///    at a time (`SyncOutbox`), and forgets a line only when the Hub has
///    said that it has it;
/// 2. DOWN: asks for "everything after N" until it has everything (N is
///    this device's position in the Hub's log, moved only in the
///    transaction that wrote the rows);
/// 3. waits — for the Hub to say that there is more, or for the cashier to
///    make something new.
/// UP comes first: what the Hub then sends down already knows about it.
///
/// A connection may end anywhere. Nothing is kept in memory that the next
/// one would need: both positions are in the database, each moved together
/// with what it stands for.
///
/// NOTHING HERE IS IN THE WAY OF A SALE: a sale is saved by the app in its
/// own transaction and logged by the triggers; this only reads the log
/// afterwards.
class ClientSession {
  ClientSession({
    required this.db,
    required this.link,
    required this.appVersion,
    this.events = const ClientEvents(),
    this.batchLimit = SyncReader.defaultLimit,
    this.pushLimit = SyncOutbox.defaultLimit,
    this.outboxPoll,
    this.now = DateTime.now,
  })  : _applier = SyncApplier(db),
        _outbox = SyncOutbox(db);

  final Database db;
  final SyncLink link;
  final String appVersion;
  final ClientEvents events;
  final int batchLimit;

  /// How many of this device's rows go up at a time.
  final int pushLimit;

  /// How often, while waiting, this device looks whether it has made
  /// something new to send. Null: only the Hub's word wakes the session (a
  /// test that drives every step itself).
  final Duration? outboxPoll;
  final DateTime Function() now;

  final SyncApplier _applier;
  final SyncOutbox _outbox;

  /// A clock that differs from the Hub's by less than this is left alone
  /// (the measurement itself is not better than that).
  static const int clockTolerance = 2000;

  /// While connected, "the Hub is here" is written down at least this
  /// often (`SyncStore.hubLiveAt`) — what the app asks before it lets a
  /// sale that is already on the Hub be corrected.
  static const Duration liveEvery = Duration(seconds: 10);

  int _liveAt = 0;

  /// Runs until the link ends. Throws [SyncRefusedException] when the Hub
  /// will not talk to this device; ends normally ([SyncLinkClosed] is
  /// swallowed) when the connection drops.
  Future<void> run() async {
    final inbox = _Inbox(link);
    try {
      final sync = SyncRepository(db);
      final identity = await sync.identity();
      if (identity == null || identity.role != DeviceRole.client) return;
      final store = SyncStore(db);
      await link.send(
        SyncMessage.json(SyncMessageType.hello, {
          'v': SyncProtocol.version,
          'shop': SyncSchema.uuidText(identity.shopId),
          'no': identity.deviceNo,
          'install': identity.deviceId,
          'name': identity.deviceName,
          'prefix': identity.numberPrefix,
          'app': appVersion,
          'schema': AppDatabase.schemaVersion,
          'cursor': await store.readInt(SyncStore.cursor),
          'pushed': await store.readInt(SyncStore.pushed),
          'pending': (await sync.pendingUploads()).shown,
        }),
      );
      final ok = (await inbox.expect(SyncMessageType.helloOk)).json;
      final offset = await _setClock(ok['time'] as int?);
      final seenAt = now().toUtc().millisecondsSinceEpoch;
      await store.write(SyncStore.lastSeenAt, seenAt);
      await _live(force: true);
      final hubName = ok['name'] as String?;
      if (hubName != null) await store.write(SyncStore.hubName, hubName);
      events.onGreeted?.call(hubName ?? '', offset);
      // Where the Hub is in THIS device's log — it knows better than this
      // device does (its answer to the last batch may have been lost).
      final hubHas = ok['pushed'] as int?;
      if (hubHas != null && hubHas != await store.readInt(SyncStore.pushed)) {
        await _outbox.acknowledge(hubHas, now: now());
      }

      var head = (ok['head'] as int?) ?? 0;
      while (true) {
        // UP: everything this device has made…
        await _pushAll(inbox, sync);
        // …DOWN: until this device has everything…
        var waiting = 0;
        while (true) {
          final cursor = await store.readInt(SyncStore.cursor);
          await link.send(
            SyncMessage.json(SyncMessageType.pull, {
              'after': cursor,
              'max': batchLimit,
              'pending': (await sync.pendingUploads()).shown,
            }),
          );
          final batch = SyncBatch.fromJson((await _rows(inbox)).json);
          final result = await _applier.apply(batch);
          head = batch.head;
          await _live();
          if (result.accepted) {
            await store.write(
              SyncStore.lastSyncAt,
              now().toUtc().millisecondsSinceEpoch,
            );
            events.onApplied?.call(result);
            waiting = result.waiting;
          }
          if (batch.reachesHead && result.accepted) break;
        }
        // Something was made meanwhile (a sale during the exchange, a note
        // of this very exchange for the audit log): up with it first.
        if (!await _outbox.isEmpty) continue;
        events.onCaughtUp?.call(waiting);
        // …then wait: for the Hub's word, or for work of this device's own.
        head = await _waitForWork(inbox, head);
      }
    } on SyncLinkClosed {
      // The connection dropped; the caller connects again.
    } finally {
      await inbox.cancel();
      await link.close();
      // The Hub is not at the other end any more — said at once, not when
      // the last "it is here" has grown old.
      try {
        if (_liveAt != 0) {
          final store = SyncStore(db);
          await store.write(SyncStore.hubLiveAt, 0);
          // …and WHEN it was last there stays written down: a connection
          // that stood for days counts up to its end, not from its greeting
          // ("the main device has not been seen for N days").
          if (_liveAt > await store.readInt(SyncStore.lastSeenAt)) {
            await store.write(SyncStore.lastSeenAt, _liveAt);
          }
        }
      } on Object {
        // The database was closed under the session (the app is leaving).
      }
    }
  }

  /// Sends this device's unsent rows until the Hub has them all.
  Future<void> _pushAll(_Inbox inbox, SyncRepository sync) async {
    var astray = 0;
    while (true) {
      final pending = await sync.pendingUploads();
      if (pending.isEmpty) return;
      final batch =
          await _outbox.read(limit: pushLimit, pending: pending.shown);
      if (batch.upTo <= batch.from) {
        // Lines only from before the acknowledged position, and nothing
        // newer: they are of rows the Hub has. Tidy up and go on.
        await _outbox.acknowledge(batch.from, now: now());
        return;
      }
      await link.send(SyncMessage.json(SyncMessageType.push, batch.toJson()));
      final ack = await _ack(inbox);
      final to = (ack['to'] as int?) ?? batch.from;
      final taken = ack['ok'] == 1;
      // Taken: the lines up to there go. Not taken: the Hub is somewhere
      // else in this device's log — the position moves there and the next
      // batch starts from it.
      await _outbox.acknowledge(
        to,
        head: taken ? batch.head : null,
        sent: taken ? batch : null,
        now: now(),
      );
      await _live();
      if (taken) {
        astray = 0;
        events.onPushed?.call(
          batch.rows.length,
          (await sync.pendingUploads()).shown,
        );
      } else if (++astray > 3) {
        throw const SyncRefusedException(SyncRefusal.protocol);
      }
    }
  }

  /// The answer to a push.
  static Future<Map<String, Object?>> _ack(_Inbox inbox) async {
    while (true) {
      final message = await inbox.next();
      if (message.type == SyncMessageType.pushAck) return message.json;
      if (message.type == SyncMessageType.notify) continue;
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
  }

  /// Returns when there is something to do: the Hub's log has grown past
  /// [head] (the new head is returned), or this device has made something.
  Future<int> _waitForWork(_Inbox inbox, int head) async {
    while (true) {
      final poll = outboxPoll;
      final message =
          poll == null ? await inbox.next() : await inbox.nextWithin(poll);
      if (message == null) {
        // Nothing from the Hub: is there work of this device's own?
        if (link.isClosed) throw const SyncLinkClosed('closed');
        await _live();
        if (!await _outbox.isEmpty) return head;
        continue;
      }
      await _live();
      if (message.type != SyncMessageType.notify) continue;
      final newHead = (message.json['head'] as int?) ?? 0;
      if (newHead > head) return newHead;
    }
  }

  /// Writes down that the Hub is here now — not more often than
  /// [liveEvery].
  Future<void> _live({bool force = false}) async {
    final at = now().toUtc().millisecondsSinceEpoch;
    if (!force && at - _liveAt < liveEvery.inMilliseconds) return;
    _liveAt = at;
    await SyncStore(db).write(SyncStore.hubLiveAt, at);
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
