import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/db_test_utils.dart';
import 'sim_cards.dart';
import 'simulator.dart';

/// THE GREETING COMES FIRST (app 1.4.5).
///
/// The main device tells every connected device when its log has grown
/// (`HubRuntime._tellNews` → [HubSession.notify], once a second in the
/// app). A device that has just connected waits for ONE thing — the answer
/// to its greeting (`helloOk`) — and takes anything else for a main device
/// that does not speak its language: it hangs up and connects again a few
/// seconds later. So "there is news" must never leave before the greeting's
/// answer, however long the main device takes to make that answer (it hands
/// out card codes first, which reads its key).
///
/// This was the "cards by hand" test of sync_runtime_test.dart failing now
/// and then (4 runs of 6 alone on the developer's machine): the news went
/// out between "this device is greeted" and the answer being sent.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;

  setUp(() async => sim = await Sim.open());
  tearDown(() => sim.close());

  /// One connection of [device] to the main device while "the log has
  /// grown" is said at EVERY turn of the event loop (the app says it once a
  /// second; here the moment between greeting and answer cannot be missed).
  /// Returns what the main device sent, in order, and how it ended.
  Future<({List<int> sent, SyncRefusal? refused, bool caughtUp})> connect(
    SimDevice device,
  ) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final sent = <int>[];
    hubEnd.onSend = (message) => sent.add(message.type);
    final identity = await device.identity();
    final head = await SyncRepository(sim.hub.db).head();
    final hubSession = HubSession(
      db: sim.hub.db,
      link: hubEnd,
      host: sim.host,
      peerDeviceNo: identity.deviceNo,
      peerAddress: '192.168.1.3',
    );
    final serving = hubSession.run();
    final news = Timer.periodic(
      Duration.zero,
      (_) => unawaited(hubSession.notify(head)),
    );
    SyncRefusal? refused;
    var caughtUp = false;
    final session = ClientSession(
      db: device.db,
      link: clientEnd,
      appVersion: Sim.appVersion,
      codeCipher: device.cipher,
      events: ClientEvents(
        onCaughtUp: (_) {
          caughtUp = true;
          clientEnd.cut();
        },
      ),
    );
    try {
      await session.run();
    } on SyncRefusedException catch (refusal) {
      refused = refusal.reason;
    } finally {
      news.cancel();
      clientEnd.cut();
      await serving;
    }
    return (sent: sent, refused: refused, caughtUp: caughtUp);
  }

  test('"there is news" never leaves before the answer to the greeting — '
      'a counter that connects while the log grows is greeted, not dropped',
      () async {
    // Cards to hand out at the greeting: the answer takes its time.
    final cards = SimCards(sim);
    final card = await cards.product('Card 5000');
    await cards.load(card, 30);
    final c2 = await sim.join('Counter 2');

    for (var round = 0; round < 3; round++) {
      await insertProduct(sim.hub.db, name: 'Tea $round');
      final result = await connect(c2);
      expect(
        result.sent.first,
        SyncMessageType.helloOk,
        reason: 'round $round: the main device sent ${result.sent}',
      );
      expect(result.refused, isNull, reason: 'round $round');
      expect(result.caughtUp, isTrue, reason: 'round $round');
    }
    expect(await cards.canSell(c2, card), greaterThan(0));
  });

  test('…nor before the answer to a REMOVED device that hands in', () async {
    final c2 = await sim.join('Counter 2');
    final no = (await c2.identity()).deviceNo;
    await insertProduct(c2.db, name: 'Made on the counter');
    expect(await DeviceRepository(sim.hub.db).revoke(no, unsent: 1), isTrue);

    final result = await connect(c2);
    expect(
      result.sent.first,
      SyncMessageType.helloOk,
      reason: 'the main device sent ${result.sent}',
    );
    // It handed in and was retired: "removed", said the proper way.
    expect(result.refused, SyncRefusal.revoked);
  });
}
