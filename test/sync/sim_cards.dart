import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/repositories/voucher_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_receiver.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';

import 'simulator.dart';

/// PREPAID CARDS IN THE SIMULATOR (app 1.4.2): loaded on the Hub through
/// the app's own `VoucherRepository.addBatch` (real codes, encrypted with
/// the Hub's own key), sold on any device through the app's own
/// `InvoiceRepository.save` — the very transaction the sale button runs.
///
/// EVERY CARD THAT IS HANDED TO A CUSTOMER IS WRITTEN DOWN HERE, in the
/// clear, the moment the sale is saved ([handedOut]: the card → who sold
/// it). That list is outside every database: it is what really happened,
/// and "a code is never sold twice" is checked against it
/// ([expectNeverTwice]), not against what a database believes.
class SimCards {
  SimCards(this.sim);

  final Sim sim;

  static final CurrencyContext _ctx = CurrencyContext.of(
    [
      Currency(
        code: 'SYP',
        nameAr: 'SYP',
        nameEn: 'SYP',
        decimalPlaces: 0,
        rate: RateFraction.one,
        rateUpdatedAt: DateTime.utc(2026),
      ),
    ],
    baseCode: 'SYP',
  );

  int _serial = 0;

  /// Every card loaded, in the clear.
  final Set<String> loaded = {};

  /// The card → the sales that handed it out ("Counter 2 #17").
  final Map<String, List<String>> handedOut = {};

  /// A card product on the Hub. Returns its uuid (text): the same on every
  /// device once it has synced.
  Future<String> product(String name) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await sim.hub.db.insert('products', {
      'name': name,
      'name_norm': name.toLowerCase(),
      'kind': 'SERVICE',
      'price_minor': 5000,
      'currency_code': 'SYP',
      'sold_from_code_stock': 1,
      'created_at': now,
      'updated_at': now,
    });
    final rows = await sim.hub.db
        .query('products', columns: ['uuid'], where: 'id = ?', whereArgs: [id]);
    return SyncSchema.uuidText(rows.single['uuid']);
  }

  static Future<int?> idOf(SimDevice device, String productUuid) async {
    final rows = await device.db.query(
      'products',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(productUuid)],
    );
    return rows.isEmpty ? null : rows.single['id'] as int?;
  }

  /// Loads [count] new cards of [productUuid] on the Hub. The cards.
  Future<List<String>> load(
    String productUuid,
    int count, {
    DateTime? expiryAt,
  }) async {
    final cards = [
      for (var i = 0; i < count; i++)
        'CARD${(_serial++).toString().padLeft(6, '0')}'
            '${sim.random.nextInt(1 << 30).toRadixString(36).toUpperCase()}',
    ];
    final report = await VoucherRepository(sim.hub.db, sim.hub.cipher).addBatch(
      productId: (await idOf(sim.hub, productUuid))!,
      parsed: parseCodeList(cards.join('\n'), columns: CodeColumns.codeOnly),
      expiryAt: expiryAt,
    );
    expect(report.added, count, reason: 'cards loaded on the Hub');
    loaded.addAll(cards);
    return cards;
  }

  /// How many cards of [productUuid] the device can sell right now.
  Future<int> canSell(SimDevice device, String productUuid) async {
    final id = await idOf(device, productUuid);
    if (id == null) return 0;
    return (await VoucherRepository(device.db, device.cipher)
            .availableByProduct())[id] ??
        0;
  }

  /// SELLS [qty] cards of [productUuid] on [device] — the app's own sale,
  /// with no connection to anybody — and writes down which cards the
  /// customer was handed. Returns them. Throws what the sale throws
  /// (`InsufficientCodeStockException` when the device holds too few).
  Future<List<String>> sell(
    SimDevice device,
    String productUuid, {
    int qty = 1,
  }) async {
    final id = (await idOf(device, productUuid))!;
    final cart = const Cart().add(
      CartLine(
        productId: id,
        name: 'Card',
        kind: ProductKind.service,
        unitPriceMinor: 5000,
        priceCurrencyCode: 'SYP',
        qtyThousandths: qty * 1000,
        codeStock: true,
      ),
    );
    final saved = await InvoiceRepository(device.db, codeCipher: device.cipher)
        .save(
      Invoice.fromCart(
        cart: cart,
        ctx: _ctx,
        createdAt: DateTime.now().add(device.clockSkew).toUtc(),
      ),
    );
    final printed = await VoucherRepository(device.db, device.cipher)
        .printableCodes(saved.id!);
    expect(printed, hasLength(qty), reason: 'a sale prints its cards');
    final cards = <String>[];
    for (final code in printed) {
      expect(code.unreadable, isFalse, reason: 'a sold card can be printed');
      cards.add(code.code!);
      handedOut
          .putIfAbsent(code.code!, () => [])
          .add('${device.name} #${saved.invoiceNo}');
    }
    return cards;
  }

  /// Tries to sell; 0 when the device holds too few (nothing was sold).
  Future<int> trySell(SimDevice device, String productUuid, {int qty = 1}) async {
    try {
      return (await sell(device, productUuid, qty: qty)).length;
    } on InsufficientCodeStockException {
      return 0;
    }
  }

  /// The cards handed out more than once.
  Map<String, List<String>> get soldTwice => {
        for (final MapEntry(:key, :value) in handedOut.entries)
          if (value.length > 1) key: value,
      };

  /// NO CARD WAS EVER HANDED TO TWO CUSTOMERS — and none that was never
  /// loaded.
  void expectNeverTwice() {
    expect(soldTwice, isEmpty, reason: 'a card was sold twice');
    expect(
      handedOut.keys.where((card) => !loaded.contains(card)),
      isEmpty,
      reason: 'a card nobody loaded was sold',
    );
  }

  /// WHERE EVERY CODE OF THE SHOP IS, by the Hub's books: "pool", "sold",
  /// "void", "frozen:N", "device:N" → how many.
  Future<Map<String, int>> census([String? productUuid]) async {
    final hub = (await sim.hub.identity()).deviceNo;
    final id = productUuid == null ? null : await idOf(sim.hub, productUuid);
    final rows = await sim.hub.db.rawQuery(
      'SELECT status, reserved_device_id AS owner, COUNT(*) AS n '
      'FROM voucher_codes ${id == null ? '' : 'WHERE product_id = ? '}'
      'GROUP BY status, reserved_device_id',
      [?id],
    );
    final out = <String, int>{};
    for (final row in rows) {
      final owner = '${row['owner']}';
      final key = switch (row['status']) {
        'SOLD' => 'sold',
        'VOID' => 'void',
        _ => owner == '$hub'
            ? 'pool'
            : owner.startsWith('x')
                ? 'frozen:${owner.substring(1)}'
                : 'device:$owner',
      };
      out[key] = (out[key] ?? 0) + (row['n']! as int);
    }
    return out;
  }

  /// The cards the Hub's books say are sold, in the clear (the Hub can
  /// read every code).
  Future<Set<String>> soldOnTheBooks() async {
    final rows = await sim.hub.db.rawQuery(
      "SELECT code_cipher FROM voucher_codes WHERE status = 'SOLD'",
    );
    return {
      for (final row in rows)
        await sim.hub.cipher.decrypt(row['code_cipher']! as List<int>),
    };
  }

  /// What [device] could hand out right now, in the clear: the codes it
  /// owns and holds a secret for.
  Future<Set<String>> sellable(SimDevice device) async {
    final rows = await device.db.rawQuery(
      'SELECT ${CodeLeases.cipherSql} AS code_cipher FROM voucher_codes c '
      "WHERE c.status = 'AVAILABLE' "
      'AND ${VoucherRepository.notReservedElsewhere}',
    );
    return {
      for (final row in rows)
        await device.cipher.decrypt(row['code_cipher']! as List<int>),
    };
  }

  /// NO TWO DEVICES CAN HAND OUT THE SAME CARD: what each could sell right
  /// now is its own alone — whatever has or has not been synced.
  Future<void> expectOneOwner(Iterable<SimDevice> devices) async {
    final owner = <String, String>{};
    for (final device in devices) {
      for (final card in await sellable(device)) {
        expect(
          owner[card],
          isNull,
          reason: '$card can be sold on ${owner[card]} AND on ${device.name}',
        );
        owner[card] = device.name;
        expect(
          handedOut.containsKey(card),
          isFalse,
          reason: '$card was sold and can still be sold on ${device.name}',
        );
      }
    }
  }
}

/// EVERYBODY CATCHES UP, AND HOLDS THE SAME SHOP: each of [devices] syncs
/// until nothing moves any more ([cuts]: through connections cut at random
/// places), then every row of the shop is compared with the Hub's, and
/// nothing may be left unsent, waiting, or half-done.
Future<void> settleShop(
  Sim sim,
  List<SimDevice> devices, {
  bool cuts = false,
  String when = '',
}) async {
  final hubLog = SyncRepository(sim.hub.db);
  for (var pass = 0;; pass++) {
    var moved = 0;
    final headBefore = await hubLog.head();
    for (final device in devices) {
      final result =
          cuts ? await sim.syncThroughCuts(device) : await sim.sync(device);
      expect(result.refused, isNull, reason: '${device.name} $when');
      expect(result.caughtUp, isTrue, reason: '${device.name} $when');
      expect(result.stuck, isEmpty, reason: '${device.name} $when');
      moved += result.pushed + result.changed;
    }
    // (A batch the Hub took whose answer was cut off moved too.)
    if (await hubLog.head() != headBefore) moved++;
    if (moved == 0) break;
    expect(pass, lessThan(14), reason: 'the shop comes to rest $when');
  }
  final shop = await shopRows(sim.hub);
  for (final device in devices) {
    final mine = await shopRows(device);
    for (final table in SyncSchema.tables) {
      expect(
        mine[table]!.keys.toSet(),
        shop[table]!.keys.toSet(),
        reason: '${device.name} — $table: the same rows $when',
      );
      for (final MapEntry(key: uuid, value: row) in shop[table]!.entries) {
        expect(
          mine[table]![uuid],
          row,
          reason: '${device.name} — $table $uuid $when',
        );
      }
    }
    expect(await SyncOutbox(device.db).isEmpty, isTrue, reason: device.name);
    expect(await SyncStore(device.db).pendingCount(), 0, reason: device.name);
    expect(
      await SyncReceiver.waitingCount(
        sim.hub.db,
        (await device.identity()).deviceNo,
      ),
      0,
      reason: '${device.name}: nothing waits on the Hub $when',
    );
    expect(await device.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    expect((await device.db.query('local_state')).single['paused'], 0);
  }
  expect(await sim.hub.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  expect((await sim.hub.db.query('local_state')).single['paused'], 0);
}
