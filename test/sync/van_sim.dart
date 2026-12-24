import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/location_repository.dart';
import 'package:souqi/data/repositories/purchase_switch.dart';
import 'package:souqi/data/repositories/stock_ledger.dart';
import 'package:souqi/data/repositories/stock_repository.dart';
import 'package:souqi/data/repositories/transfer_repository.dart';
import 'package:souqi/data/repositories/van_repository.dart';
import 'package:souqi/data/repositories/year_archive_repository.dart';
import 'package:souqi/data/sync/archive_mirror.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/field_copy.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/stock.dart';
import 'package:souqi/domain/models/transfer.dart';
import 'package:souqi/domain/models/van.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'field_sim.dart';
import 'ops_14d.dart';
import 'place_sim.dart';
import 'simulator.dart';
import 'stock_sim.dart';

/// VANS, DISTRIBUTORS' PHONES AND AN ARCHIVED YEAR IN THE CHAOS (app 2.0.7,
/// docs/inventory-design.md §16, §18.3).
///
/// [vans]: the owner gives a counter a van and makes it a distributor's
/// phone, loads the van, gives it another place, makes it an ordinary
/// counter and a distributor's phone again; whoever sells from a van ends
/// its day (all of it back, some of it, damaged, missing); and somebody
/// tries to make a distributor's phone the main device. EVERY message the
/// main device sends such a phone is read ([FieldSim]), and at every rest
/// the phone holds the rows it should and nothing else, its file included.
///
/// [archives]: the shop has a year behind it, with stock ([past]); the main
/// device archives it a few invoices at a time while everybody goes on
/// selling, the counters follow a few at a time. Each step is looked at:
/// only sales go, with their own movements — sold, voided, returned, of that
/// year —, and never a delivery, a count, a loss or a transfer.
///
/// It throws its own dice.
class ChaosVans {
  ChaosVans(
    this.sim,
    this.random,
    this.say, {
    required this.vans,
    required this.archives,
  }) {
    if (vans) sim.beforeSync = _known;
  }

  final Sim sim;
  final Random random;
  final void Function(String line) say;
  final bool vans;
  final bool archives;

  late final FieldSim field = FieldSim(sim)
    // What suppliers are called in the simulator (`PurchaseOps`).
    ..secrets.addAll(const ['Supplier ', 'Wholesaler ']);

  /// How many steps of each kind did something (`SOUQI_CHAOS_STATS=1`).
  final Map<String, int> done = {};

  int _serial = 0;

  bool get wants => (vans || archives) && random.nextInt(2) == 0;

  T? _one<T>(List<T> of) => of.isEmpty ? null : of[random.nextInt(of.length)];

  void _did(SimDevice device, String what) {
    done[what] = (done[what] ?? 0) + 1;
    say('${device.name}: $what');
  }

  Future<void> step(List<SimDevice> counters) async {
    final hub = sim.hub;
    if (archives && (!vans || random.nextInt(3) == 0)) {
      final counter = _one(counters);
      if (counter != null && random.nextInt(3) == 0) {
        await _follow(counter, limit: 1 + random.nextInt(4), most: 2);
      } else {
        await _archive();
      }
      return;
    }
    if (!vans) return;
    final counter = _one(counters);
    switch (random.nextInt(11)) {
      case 0 || 1 || 2:
        await _load(hub);
      case 3 || 4 || 5:
        final sellers = [
          for (final device in counters)
            if (await _van(device) != null) device,
        ];
        final seller = _one(sellers);
        if (seller != null) await _endDay(seller);
      case 6:
        if (counter != null) await equip(counter);
      case 7 || 8:
        if (counter != null) await _otherKind(counter);
      default:
        await _refused(counters);
    }
  }

  // ---- Distributors' phones --------------------------------------------------

  static Future<int> _no(SimDevice device) async =>
      (await device.identity()).deviceNo;

  /// Whether the main device must treat [client] as a distributor's phone:
  /// the owner says so — or the phone still is one, and this main device
  /// has never given it anything (`DeviceRepository.stillField`).
  Future<bool> isField(SimDevice client) async {
    if (!vans) return false;
    final hub = sim.hub.db;
    final no = await _no(client);
    final row = await hub.query('devices',
        columns: ['field_copy'], where: 'device_no = ?', whereArgs: [no]);
    if (row.isNotEmpty && row.first['field_copy'] == 1) return true;
    return await FieldPhone.isOne(client.db) &&
        await FieldCopy.given(hub, no) == FieldCopy.wholeShop;
  }

  /// The net reads what is sent to [client] when it is one.
  Future<void> _known(SimDevice client) async => await isField(client)
      ? field.phones.add(client.name)
      : field.phones.remove(client.name);

  /// Everybody of [devices] who holds the whole shop.
  Future<List<SimDevice>> whole(Iterable<SimDevice> devices) async => [
        for (final device in devices)
          if (!await isField(device)) device,
      ];

  /// Whether [device] may become the main device: it holds everything — and
  /// for a move ([asked]: by the main device) the owner says so too.
  Future<bool> mayLead(SimDevice device, {required bool asked}) async {
    if (!vans) return true;
    if (await FieldPhone.holdsLess(device.db)) return false;
    return !asked ||
        !await isField(device) &&
            await FieldCopy.given(sim.hub.db, await _no(device)) ==
                FieldCopy.wholeShop;
  }

  /// THE OWNER GIVES [counter] A VAN of its own and makes it a distributor's
  /// phone. (Stock and several places are switched on for it.)
  Future<void> equip(SimDevice counter) async {
    final db = sim.hub.db;
    await PlaceOps.allowed(() async {
      if (await StockLedger.switchedOnAt(db) == null) {
        await StockRepository(db).switchOn();
        await SimStock.noteSoldBefore(db);
      }
      final places = LocationRepository(db);
      if (!await LocationRepository.isOn(db)) await places.switchOn();
      final van = await places.add(
        name: 'Van ${_serial++} of ${counter.name}',
        kind: StockLocation.van,
      );
      if (random.nextBool()) {
        await StockRepository(db).restIsZero(locationId: van);
      }
      await places.setDeviceLocation(await _no(counter), van);
      _did(sim.hub, 'gives a van');
      say('   … to ${counter.name}');
    });
    await _setField(counter, true);
  }

  Future<void> _setField(SimDevice counter, bool on) async {
    if (await DeviceRepository(sim.hub.db)
        .setField(await _no(counter), field: on, approvedBy: 'Owner')) {
      _did(sim.hub, on ? 'makes a field phone' : 'ends a field phone');
      say('   … ${counter.name}');
    }
  }

  Future<void> _otherKind(SimDevice counter) async =>
      _setField(counter, !await isField(counter));

  /// Somebody tries to make a distributor's phone the main device — on the
  /// phone, and from the main device. Neither does anything.
  Future<void> _refused(List<SimDevice> counters) async {
    for (final device in counters) {
      if (await FieldPhone.holdsLess(device.db)) {
        await expectLater(
          HubChange.promote(device.db, approvedBy: 'Owner'),
          throwsA(isA<FieldPhoneException>()),
          reason: '${device.name} does not hold the shop',
        );
        expect(await HubMoves.isMain(device), isFalse, reason: device.name);
        _did(device, 'is not made the main device');
      }
      // (What the main device knows. A phone that has not heard that its
      // comparison went through compares again before it takes over.)
      final here = await sim.hub.db.query('devices',
          columns: ['field_copy'],
          where: 'device_no = ?',
          whereArgs: [await _no(device)]);
      if (here.firstOrNull?['field_copy'] == 1 ||
          await FieldCopy.given(sim.hub.db, await _no(device)) !=
              FieldCopy.wholeShop) {
        await expectLater(
          HubChange.startMove(sim.hub.db, await _no(device),
              approvedBy: 'Owner'),
          throwsA(isA<MoveNotPossibleException>()),
          reason: '${device.name} gets no hand-over',
        );
      }
    }
  }

  // ---- A van's day -------------------------------------------------------------

  /// The van [device] sells from; null = it sells from another place.
  static Future<int?> _van(SimDevice device) async {
    final db = device.db;
    final place = await (await StockLedger.open(db))?.sellsFrom();
    if (place == null) return null;
    final rows = await db.query('stock_locations',
        columns: ['kind'], where: 'id = ?', whereArgs: [place]);
    return rows.single['kind'] == 'VAN' ? place : null;
  }

  static Future<int?> _shop(Database db) async =>
      (await db.rawQuery('SELECT ${StockLedger.shopLocationSql} AS id'))
          .single['id'] as int?;

  /// "LOAD VAN": from what it sold, from its last load, or from a list.
  Future<void> _load(SimDevice device) => PlaceOps.allowed(() async {
        final db = device.db;
        final repository = VanRepository(db);
        final van = _one(await repository.vans());
        final shop = await _shop(db);
        if (van == null || shop == null) return;
        final id = van.place.id;
        final now = DateTime.now();
        var goods = switch (random.nextInt(3)) {
          0 => await repository.soldGoods(id,
              from: now.subtract(const Duration(days: 1)),
              to: now.add(const Duration(days: 1))),
          1 => await repository.lastLoad(id),
          _ => const <VanGoods>[],
        };
        if (goods.isEmpty) {
          final products = await db.query('products',
              where: StockLedger.trackedSql('products'), orderBy: 'id');
          goods = [
            for (final product in {
              for (var i = 1 + random.nextInt(4); i > 0; i--)
                ?_one(products),
            })
              VanGoods(
                productId: product['id']! as int,
                name: product['name']! as String,
                unitId: null,
                qtyThousandths: 1000 * (1 + random.nextInt(20)),
              ),
          ];
        }
        await TransferRepository(db).send(fromId: shop, toId: id, lines: [
          for (final item in goods.take(6))
            TransferDraftLine(
              productId: item.productId,
              productName: item.name,
              qtyThousandths: item.qtyThousandths,
              baseQtyThousandths: item.qtyThousandths,
            ),
        ]);
        _did(device, 'loads a van');
      });

  /// THE END OF THE DAY of the van [device] sells from.
  Future<void> _endDay(SimDevice device) => PlaceOps.allowed(() async {
        final db = device.db;
        final van = (await _van(device))!;
        final shop = await _shop(db);
        if (shop == null) return;
        final now = DateTime.now();
        final repository = VanRepository(db);
        final day = await repository.day(
          van,
          from: now.subtract(const Duration(days: 1)),
          to: now.add(const Duration(days: 1)),
        );
        if (day.isEmpty) return;
        final all = random.nextBool();
        final counts = <VanCount>[];
        for (final line in day.take(12)) {
          var left = max(0, line.expectedThousandths);
          int some(int oneIn) {
            if (random.nextInt(oneIn) > 0 || left == 0) return 0;
            final part = min(left, 1000 * (1 + random.nextInt(2)));
            left -= part;
            return part;
          }

          final damaged = some(4);
          some(4); // (Missing: said by nobody.)
          final back = all ? left : (left ~/ 2000) * 1000;
          counts.add(
            VanCount(
              productId: line.productId,
              name: line.name,
              expectedThousandths: line.expectedThousandths,
              damagedThousandths: damaged,
              backThousandths: back,
              staysThousandths: left - back,
            ),
          );
        }
        await repository.endDay(vanId: van, shopId: shop, counts: counts);
        _did(device, 'ends the day of its van');
      });

  // ---- The year behind the shop ------------------------------------------------

  static final int _year = DateTime.now().year - 1;
  static final DateTime _from = DateTime(_year);
  static final DateTime _to = DateTime(_year + 1);

  /// The invoices that went into the archive.
  final Set<String> archived = {};

  /// Those of them the main device does not hold (all of them, unless a main
  /// device that is away archived one the shop still has).
  Future<Set<String>> goneNow() async {
    if (archived.isEmpty) return const {};
    final held = await _uuids(sim.hub.db, 'invoices');
    return archived.difference(held);
  }

  /// THE OWNER HAD DELETED THE SALE [uuid] on the main device [old], which is
  /// away now, and a counter that never heard of it still holds it. A sale of
  /// a year [old] has archived goes from that counter with the year, and
  /// stays deleted — if the new main device knows of the year. If not, the
  /// sale comes back, like any other: either is right (seed 30904).
  Future<void> mayGoWithTheYear(SimDevice old, SimDevice at, String uuid) async {
    if ((await old.db.query('archive_runs', where: 'completed_at IS NOT NULL'))
        .isEmpty) {
      return;
    }
    final sale = (await at.db.query('invoices',
            columns: ['created_at'],
            where: 'uuid = ?',
            whereArgs: [SyncSchema.uuidFromText(uuid)]))
        .single['created_at']! as int;
    if (sale >= _from.toUtc().millisecondsSinceEpoch &&
        sale < _to.toUtc().millisecondsSinceEpoch) {
      archived.add(uuid);
    }
  }

  static Future<Set<String>> _uuids(Database db, String table) async => {
        for (final row in await db.query(table, columns: ['uuid']))
          SyncSchema.uuidText(row['uuid']),
      };

  static Future<T> _then<T>(DateTime at, Future<T> Function() run) async {
    ShopClock.apply(at.difference(DateTime.now()).inMilliseconds);
    try {
      return await run();
    } finally {
      ShopClock.reset();
    }
  }

  /// A YEAR OF SALES on the main device, before anybody joined: stock kept
  /// since the December before it, sales voided and returned in that year
  /// and after it. Returns the invoices.
  Future<List<String>> past({required bool stock}) async {
    if (!archives) return const [];
    final db = sim.hub.db;
    final shop = SimShop(sim);
    await db.insert(
      'settings',
      {'key': 'void_max_age_days', 'value': '0', 'updated_at': 0},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    final products = [
      for (var i = 0; i < 4; i++)
        await shop.product(sim.hub, 'Past $i', price: 1000 * (i + 1)),
    ];
    if (stock) {
      await _then(DateTime(_year - 1, 12), () async {
        await StockRepository(db).switchOn();
        if (random.nextInt(4) > 0) await PurchaseSwitch(db).on();
      });
      for (final product in products) {
        await SimStock.count(sim.hub, product, 20 + random.nextInt(30),
            at: DateTime(_year - 1, 12, 2));
        if (random.nextInt(4) == 0) continue;
        await StockLedger.setCost(
          db,
          productId: (await SimShop.idOf(sim.hub, 'products', product))!,
          costE6: 1000000 * (100 + random.nextInt(900)),
          currencyCode: 'SYP',
          at: DateTime(_year - 1, 12, 3),
        );
      }
    }
    final customer = await shop.customer(sim.hub, 'Past customer');
    final corrections =
        InvoiceCorrectionRepository(db, codeCipher: sim.hub.cipher);
    final sold = <String>[];
    final days = [
      for (var i = 10 + random.nextInt(8); i > 0; i--) random.nextInt(364),
    ]..sort();
    for (final day in days) {
      final at = DateTime(_year, 1, 1 + day, 9 + random.nextInt(9));
      final credit = random.nextInt(4) == 0;
      final sale = await _then(
        at,
        () => shop.sell(
          sim.hub,
          {
            for (var i = 1 + random.nextInt(2); i > 0; i--)
              _one(products)!: 1 + random.nextInt(4),
          },
          customer: credit ? customer : null,
          paid: credit ? 0 : null,
          at: at,
        ),
      );
      sold.add(sale.uuid);
      final then = random.nextBool()
          ? at.add(const Duration(hours: 1))
          : DateTime(_year + 1, 1, 2, 9 + random.nextInt(9));
      switch (random.nextInt(6)) {
        case 0:
          await _then(
            then,
            () => corrections.voidInvoice(sale.id, reason: 'old', now: then),
          );
        case 1:
          await _then(
            then,
            () => corrections.saveReturn(
              ReturnDraft(
                invoiceId: sale.id,
                lines: [
                  ReturnLineRequest(
                    invoiceItemId: sale.invoice.items.first.id!,
                    qtyThousandths: 1000,
                  ),
                ],
              ),
              now: then,
            ),
          );
      }
      if (stock && random.nextInt(4) == 0) {
        // The shelf is counted again now and then.
        await SimStock.count(sim.hub, _one(products)!, random.nextInt(40),
            at: at.add(const Duration(hours: 2)));
      }
    }
    say('${sim.hub.name}: ${sold.length} sales of $_year');
    return sold;
  }

  /// One step of the main device: the run begins, a few invoices go, or it
  /// is finished. Whether anything was done.
  Future<bool> _archive() async {
    final hub = sim.hub;
    final years = YearArchiveRepository(hub.db);
    final run = await years.pendingRun();
    if (run == null) {
      final facts = await years.facts(_from, _to);
      if (facts.invoices == 0) return false;
      try {
        await years.begin(
          from: _from,
          to: _to,
          label: '$_year',
          fileName: 'chaos-${_serial++}.souqiarchive',
          exported: facts,
        );
      } on ArchiveRefusedException catch (error) {
        say('${hub.name}: the archive — $error');
        return false;
      }
      _did(hub, 'begins to archive');
      return true;
    }
    if (await _chunk(hub, years, run) > 0) return true;
    if (!await years.complete(run)) return false;
    _did(hub, 'has archived the year');
    return true;
  }

  /// A few invoices go — looked at from outside: nothing but sales of that
  /// year and their own movements of that year.
  Future<int> _chunk(
    SimDevice hub,
    YearArchiveRepository years,
    ArchiveRun run,
  ) async {
    final db = hub.db;
    final from = _from.toUtc().millisecondsSinceEpoch;
    final to = _to.toUtc().millisecondsSinceEpoch;
    final invoices = {
      for (final row in await db.query('invoices',
          columns: ['uuid', 'created_at']))
        SyncSchema.uuidText(row['uuid']): row['created_at']! as int,
    };
    final moves = await SimStock.movements(db);
    final removed = await years.removeChunk(
      run,
      baseDecimals: 0,
      limit: 1 + random.nextInt(5),
    );
    final left = await _uuids(db, 'invoices');
    for (final MapEntry(key: uuid, value: at) in invoices.entries) {
      if (left.contains(uuid)) continue;
      expect(at >= from && at < to, isTrue, reason: 'only that year goes');
      archived.add(uuid);
    }
    final still = await SimStock.movements(db);
    for (final MapEntry(key: id, value: row) in moves.entries) {
      if (still.containsKey(id)) continue;
      expect(const {'SALE', 'SALE_VOID', 'RETURN'}, contains(row['type']),
          reason: '${hub.name}: the archive took a ${row['type']}');
      final at = row['moved_at']! as int;
      expect(at >= from && at < to, isTrue,
          reason: '${hub.name}: a movement of that year only');
      goods?.archived.add(id);
    }
    expect(still.length, lessThanOrEqualTo(moves.length));
    await SimStock.expectLevelsAreSums(hub, when: 'half way through an archive');
    if (removed > 0) _did(hub, 'archives some invoices');
    return removed;
  }

  /// The book of movements of the day, when it keeps one.
  StockBook? goods;

  /// A counter follows an archive that is finished.
  Future<bool> _follow(SimDevice counter, {int? limit, int? most}) async {
    var did = false;
    final mirror = ArchiveMirror(counter.db);
    for (var i = 0; most == null || i < most; i++) {
      final step = limit == null
          ? await mirror.step()
          : await mirror.step(limit: limit);
      if (!step.more) break;
      did = true;
      if (step.removed > 0) _did(counter, 'follows the archive');
    }
    if (did) {
      await SimStock.expectLevelsAreSums(counter,
          when: 'half way through following an archive');
    }
    return did;
  }

  /// Whatever archive was begun is finished, and everybody follows it:
  /// whether that changed anything (then the shop must settle once more).
  Future<bool> settleArchive(List<SimDevice> counters) async {
    if (!archives) return false;
    var did = false;
    if (await YearArchiveRepository(sim.hub.db).pendingRun() != null) {
      while (await YearArchiveRepository(sim.hub.db).pendingRun() != null) {
        if (!await _archive()) break;
        did = true;
      }
    }
    for (final counter in counters) {
      if (await _follow(counter)) did = true;
    }
    return did;
  }

  // ---- At rest -----------------------------------------------------------------

  /// A distributor's phone holds what it should and nothing else, says
  /// nothing it should not, and its own place has the stock the main device
  /// says it has.
  Future<void> expectField(
    SimDevice device, {
    String when = '',
    Map<String, Map<String, Map<String, Object?>>>? wanted,
    Map<String, Map<String, Map<String, Object?>>>? mine,
  }) async {
    await FieldSim.expectSame(sim.hub, device,
        when: when, wanted: wanted, mine: mine);
    await field.expectHoldsNothing(device, when: when);
    await SimStock.expectLevelsAreSums(device, when: when);
    final place = await (await StockLedger.open(device.db))?.sellsFrom();
    if (place == null) return;
    final uuid = SyncSchema.uuidText((await device.db.query('stock_locations',
            columns: ['uuid'], where: 'id = ?', whereArgs: [place]))
        .single['uuid']);
    Future<Map<String, String>> there(SimDevice of) async => {
          for (final MapEntry(:key, :value)
              in (await SimStock.levels(of.db)).entries)
            if (key.endsWith('@ $uuid')) key: value,
        };
    expect(await there(device), await there(sim.hub),
        reason: '$when — ${device.name}: the stock of its own place');
  }
}
