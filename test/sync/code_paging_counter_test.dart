import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/constants/settings_keys.dart';
import 'package:souqi/core/utils/voucher_format.dart';
import 'package:souqi/data/repositories/settings_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sim_cards.dart';
import 'simulator.dart';

/// A BATCH OF 1,250 CARD CODES IN A SHOP WITH SEVERAL DEVICES (app 1.4.5:
/// the lists of codes no longer stop at 500), against the simulator — real
/// database files, the app's own join, sync and sale.
///
/// The main device reads every code of the batch; a counter holds the rows
/// of all of them and the secret of the few it was handed. Both page
/// through the whole batch, both count all of it, and neither shows more of
/// a code than its mask.
void main() {
  setUpAll(sqfliteFfiInit);

  late Sim sim;
  late SimCards cards;
  late String card;

  setUp(() async {
    sim = await Sim.open();
    cards = SimCards(sim);
    card = await cards.product('Card 5000');
  });
  tearDown(() => sim.close());

  Future<List<VoucherCodeView>> allPages(
    VoucherRepository repository,
    int batchId,
  ) async {
    final all = <VoucherCodeView>[];
    var pages = 0;
    for (;;) {
      final page = await repository.codesOfBatchPage(
        batchId,
        afterId: all.isEmpty ? 0 : all.last.id,
      );
      pages++;
      all.addAll(page);
      if (page.length < VoucherRepository.pageSize) break;
    }
    expect(pages, (all.length / VoucherRepository.pageSize).floor() + 1);
    return all;
  }

  Future<int> onlyBatch(SimDevice device) async =>
      (await device.db.query('voucher_batches')).single['id']! as int;

  Future<List<int>> idsOn(SimDevice device) async => [
        for (final row in await device.db
            .query('voucher_codes', columns: ['id'], orderBy: 'id'))
          row['id']! as int,
      ];

  test('the main device and a counter both look through all 1,250 codes of '
      'a batch — each sees the tail of what it can read, and no more',
      () async {
    // Nothing is handed out by itself: the counter gets what the owner
    // gives it.
    await SettingsRepository(sim.hub.db)
        .setInt(SettingsKeys.codeLeaseSize, 0);
    final loaded = await cards.load(card, 1250);
    final c2 = await sim.join('Counter 2');
    final productId = (await SimCards.idOf(sim.hub, card))!;
    final deviceNo = (await c2.identity()).deviceNo;
    expect(
      await CodeLeases(sim.hub.db).handOver(
        deviceNo,
        productId: productId,
        count: 30,
        approvedBy: 'Owner',
      ),
      30,
    );
    await settleShop(sim, [c2]);

    // THE MAIN DEVICE: every code, in the order they were loaded.
    final hub = VoucherRepository(sim.hub.db, sim.hub.cipher);
    final hubBatch = await onlyBatch(sim.hub);
    final onHub = await allPages(hub, hubBatch);
    expect([for (final c in onHub) c.id], await idsOn(sim.hub));
    expect(
      [for (final c in onHub) c.masked],
      [for (final plain in loaded) maskCode(plain)],
    );
    var facts = (await hub.batchById(hubBatch))!;
    expect((facts.total, facts.available, facts.sold), (1250, 1250, 0));
    // What each device holds is counted over the whole batch too.
    final held = {
      for (final device
          in await CodeLeases(sim.hub.db).perDevice(productId: productId))
        device.deviceNo: device.free,
    };
    expect(held[deviceNo], 30);
    expect(held.values.fold<int>(0, (sum, n) => sum + n), 1250);

    // THE COUNTER: the same 1,250 rows. The thirty it was handed show
    // their last characters; the rest are the main device's to read.
    final counter = VoucherRepository(c2.db, c2.cipher);
    final batch = await onlyBatch(c2);
    final onCounter = await allPages(counter, batch);
    expect([for (final c in onCounter) c.id], await idsOn(c2));
    expect(onCounter, hasLength(1250));
    final mine = await cards.sellable(c2);
    expect(mine, hasLength(30));
    expect(
      [
        for (final c in onCounter)
          if (!c.unreadable) c.masked,
      ]..sort(),
      [for (final plain in mine) maskCode(plain)]..sort(),
    );
    expect(
      {
        for (final c in onCounter)
          if (c.unreadable) c.masked,
      },
      {codeFullyMasked},
    );
    expect(onCounter.where((c) => c.unreadable), hasLength(1220));
    facts = (await counter.batchById(batch))!;
    expect((facts.total, facts.available, facts.sold), (1250, 1250, 0));

    // It sells one, with no connection; once that has reached the main
    // device both lists show it sold and both heads count it.
    final sold = await cards.sell(c2, card);
    await settleShop(sim, [c2]);
    for (final (repository, id) in [(hub, hubBatch), (counter, batch)]) {
      final listed = await allPages(repository, id);
      expect(listed, hasLength(1250));
      expect(
        listed.where((c) => c.status == VoucherStatus.sold),
        hasLength(1),
      );
      facts = (await repository.batchById(id))!;
      expect((facts.total, facts.available, facts.sold), (1250, 1249, 1));
    }
    expect(
      (await allPages(hub, hubBatch))
          .firstWhere((c) => c.status == VoucherStatus.sold)
          .masked,
      maskCode(sold.single),
    );
    cards.expectNeverTwice();
  });
}
