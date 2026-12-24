import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/security/code_cipher.dart'
    show CodeUnreadableException;
import 'package:souqi/core/vouchers/code_import.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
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
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';

import 'ops_14d.dart';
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

  /// Every card sale made here, by its invoice (uuid text), and the last
  /// one.
  final Map<String, CardSale> sales = {};
  late CardSale last;

  /// The cards a customer brought back that were taken as USED (app
  /// 1.4.3): never to be sold again, by anybody.
  final Set<String> used = {};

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
    String? customer,
  }) async {
    final id = (await idOf(device, productUuid))!;
    // Whose cards they are (the customer's uuid), when the sale says so.
    final buyer = customer == null
        ? null
        : (await device.db.query(
            'customers',
            where: 'uuid = ?',
            whereArgs: [SyncSchema.uuidFromText(customer)],
          ))
            .single;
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
        customerId: buyer?['id'] as int?,
        customerName: buyer?['name'] as String?,
        customerPhone: buyer?['phone'] as String?,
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
    final uuid = SyncSchema.uuidText(
      (await device.db.query('invoices',
              columns: ['uuid'], where: 'id = ?', whereArgs: [saved.id]))
          .single['uuid'],
    );
    last = sales[uuid] = CardSale(
      uuid,
      device,
      saved.invoiceNo,
      saved.totalMinor,
      productUuid,
      cards,
    );
    return cards;
  }

  /// The card in the clear of every code of the shop, by the code's uuid
  /// (the main device can read every code).
  Future<Map<String, String>> _cardsByUuid() async => {
        for (final row in await sim.hub.db
            .query('voucher_codes', columns: ['uuid', 'code_cipher']))
          SyncSchema.uuidText(row['uuid']):
              await sim.hub.cipher.decrypt(row['code_cipher']! as List<int>),
      };

  /// A CUSTOMER BRINGS CARDS BACK TO [by] (app 1.4.3) — any device, not
  /// only the one that sold them: with [voidIt] the whole sale [sale] is
  /// voided, otherwise [count] of its cards are returned (a return document
  /// of [by]). [toShelf]: the cards go back into stock, to be sold again;
  /// otherwise they are taken as used. The cards that came back.
  ///
  /// The flow is the app's: first the main device's yes when [by] needs
  /// one (`CorrectionNotNow` without it — nothing is written then), then
  /// the app's own void / return.
  Future<List<String>> takeBack(
    SimDevice by,
    CardSale sale, {
    int count = 1,
    bool voidIt = false,
    required bool toShelf,
    bool connected = true,
  }) async {
    var done = false;
    try {
      final cards =
          await _takeBack(by, sale, count, voidIt, toShelf, connected);
      done = true;
      return cards;
    } finally {
      // The connection that gave the claim is over; a correction that was
      // not made lets go of the invoice.
      await Ops14d.endOfCorrection(sim, by, sale.uuid, done: done);
    }
  }

  Future<List<String>> _takeBack(
    SimDevice by,
    CardSale sale,
    int count,
    bool voidIt,
    bool toShelf,
    bool connected,
  ) async {
    final why = await Ops14d.claimInvoice(
      sim,
      by,
      sale.uuid,
      connected: connected,
    );
    if (why != null) throw CorrectionNotNow(why);
    final id = (await by.db.query(
      'invoices',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(sale.uuid)],
    ))
        .single['id']! as int;
    final disposal =
        toShelf ? CodeDisposal.returnToStock : CodeDisposal.voidCode;
    final repository =
        InvoiceCorrectionRepository(by.db, codeCipher: by.cipher);
    final List<String> cards;
    if (voidIt) {
      await repository.voidInvoice(id, reason: 'not wanted', codes: disposal);
      cards = sale.out.toList();
    } else {
      final line = (await repository.returnableLines(id))
          .firstWhere((line) => line.hasCodes);
      final picked = line.codes.take(count).toList();
      expect(picked, hasLength(count), reason: 'cards of the sale to return');
      // Which cards they are: by what is the same on every device.
      final uuids = [
        for (final row in await by.db.query(
          'voucher_codes',
          columns: ['uuid'],
          where: 'id IN (${List.filled(picked.length, '?').join(', ')})',
          whereArgs: [for (final code in picked) code.id],
        ))
          SyncSchema.uuidText(row['uuid']),
      ];
      final clear = await _cardsByUuid();
      cards = [for (final uuid in uuids) clear[uuid]!];
      // A card another device took back already can still be OFFERED
      // here (that device has not sent its correction yet) — but the
      // return must then be refused: that device holds the invoice until
      // its correction arrives. Taken back twice is the fault.
      await repository.saveReturn(
        ReturnDraft(
          invoiceId: id,
          method: RefundMethod.cash,
          reason: 'not wanted',
          lines: [
            ReturnLineRequest(
              invoiceItemId: line.item.id!,
              qtyThousandths: count * 1000,
              codes: {for (final code in picked) code.id: disposal},
            ),
          ],
        ),
      );
      if (!sale.out.containsAll(cards)) {
        // What every device knows of the offered cards — for whoever
        // chases it.
        final rows = <String>[];
        for (final device in [sim.hub, ...sim.clients]) {
          for (final row in await device.db.rawQuery(
            'SELECT c.status, c.reserved_device_id, c.invoice_id, '
            'c.invoice_item_id, c.sold_invoice_no, c.row_version, '
            'c.device_id, i.invoice_no FROM voucher_codes c '
            'LEFT JOIN invoices i ON i.id = c.invoice_id WHERE c.uuid IN '
            '(${List.filled(uuids.length, '?').join(', ')})',
            [for (final uuid in uuids) SyncSchema.uuidFromText(uuid)],
          )) {
            rows.add('${device.name}: $row');
          }
        }
        fail('A CARD TAKEN BACK TWICE: ${by.name} took back $cards from '
            'sale ${sale.invoiceNo} of ${sale.device.name} — the cards '
            'still out on it were ${sale.out} (it handed out ${sale.cards}'
            '${sale.voided ? ', voided' : ''}); who handed each out: '
            '${{for (final card in cards) card: handedOut[card]}}; the code '
            'rows after it:\n${rows.join('\n')}');
      }
    }
    sale.out.removeAll(cards);
    if (voidIt) sale.voidedBy = by;
    if (toShelf) {
      cameBack(cards);
    } else {
      used.addAll(cards);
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

  /// A CUSTOMER BROUGHT [cards] BACK and they went back on the shelf (app
  /// 1.4.3: the sale was voided or returned with "back into stock"): they
  /// are with nobody now, and may be handed out once more. A card that was
  /// taken back as USED stays written down — it is never sold again.
  void cameBack(Iterable<String> cards) => cards.forEach(handedOut.remove);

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

  /// Every device's row of [card] (for a failure's story): status, who
  /// holds it, the sale it is on, its version, who wrote it last.
  Future<List<String>> whereIs(String card) async {
    Object? uuid;
    for (final row in await sim.hub.db
        .rawQuery('SELECT uuid, code_cipher FROM voucher_codes')) {
      try {
        if (await sim.hub.cipher.decrypt(row['code_cipher']! as List<int>) ==
            card) {
          uuid = row['uuid'];
          break;
        }
      } on CodeUnreadableException {
        continue;
      }
    }
    if (uuid == null) return ['$card: not on the main device'];
    return [
      '$card = voucher_codes ${SyncSchema.uuidText(uuid)}',
      for (final device in {sim.hub, ...sim.clients})
        for (final row in await device.db.rawQuery(
          'SELECT c.status, c.reserved_device_id, c.status_note, '
          'c.sold_invoice_no, i.invoice_no, i.voided_at, c.row_version, '
          'c.device_id, c.updated_at FROM voucher_codes c '
          'LEFT JOIN invoices i ON i.id = c.invoice_id WHERE c.uuid = ?',
          [uuid],
        ))
          '  ${device.name}: $row',
      '  handed out (the test): ${handedOut[card]}',
    ];
  }

  /// What [device] could hand out right now, in the clear: the codes it
  /// owns and holds a secret for.
  Future<Set<String>> sellable(SimDevice device) async {
    final rows = await device.db.rawQuery(
      'SELECT ${CodeLeases.cipherSql} AS code_cipher, c.reserved_device_id, '
      'c.uuid, c.row_version FROM voucher_codes c '
      "WHERE c.status = 'AVAILABLE' "
      'AND ${VoucherRepository.notReservedElsewhere}',
    );
    final out = <String>{};
    for (final row in rows) {
      try {
        out.add(await device.cipher.decrypt(row['code_cipher']! as List<int>));
      } on CodeUnreadableException {
        // A card this device would offer and cannot read: it could not
        // sell it either.
        fail('${device.name} offers a card it cannot read (reserved for '
            '${row['reserved_device_id']}, ${SyncSchema.uuidText(row['uuid'])}'
            ', row_version ${row['row_version']}; it is device '
            '${(await device.identity()).deviceNo}, '
            '${(await device.identity()).role.name}) — '
            '${rows.length} cards offered');
      }
    }
    return out;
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

/// One card sale: who made it, and the cards the customer still holds.
class CardSale {
  CardSale(
    this.uuid,
    this.device,
    this.invoiceNo,
    this.totalMinor,
    this.product,
    Iterable<String> cards,
  )   : cards = List.unmodifiable(cards),
        out = {...cards};

  /// The invoice, the same on every device.
  final String uuid;
  final SimDevice device;
  final int invoiceNo;
  final int totalMinor;

  /// The card product (uuid text).
  final String product;

  /// The cards it handed out.
  final List<String> cards;

  /// Those of them nobody has brought back.
  final Set<String> out;

  bool get voided => voidedBy != null;

  /// The device that voided it. The main device learns of it from that
  /// device — and from no other.
  SimDevice? voidedBy;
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
  // Compares a device that does not hold everything (app 2.0.7) and says
  // that it did.
  Future<bool> Function(SimDevice device)? compared,
  // False: everybody sends and takes, nothing is looked at yet.
  bool compare = true,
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
  if (!compare) return;
  final shop = await shopRows(sim.hub);
  for (final device in devices) {
    final done = await compared?.call(device) ?? false;
    final mine = done ? shop : await shopRows(device);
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
