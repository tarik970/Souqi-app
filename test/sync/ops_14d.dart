import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:souqi/core/money/exchange.dart';
import 'package:souqi/core/sync/link.dart';
import 'package:souqi/core/sync/noise_link.dart' show syncKeyFingerprint;
import 'package:souqi/core/sync/pairing_code.dart';
import 'package:souqi/core/utils/normalize.dart';
import 'package:souqi/data/db/sync_schema.dart';
import 'package:souqi/data/repositories/customer_merge_repository.dart';
import 'package:souqi/data/repositories/customer_repository.dart';
import 'package:souqi/data/repositories/debt_repository.dart';
import 'package:souqi/data/repositories/expense_repository.dart';
import 'package:souqi/data/repositories/invoice_correction_repository.dart';
import 'package:souqi/data/repositories/invoice_repository.dart';
import 'package:souqi/data/repositories/product_repository.dart';
import 'package:souqi/data/repositories/sync_repository.dart';
import 'package:souqi/data/sync/code_leases.dart';
import 'package:souqi/data/sync/correction_claims.dart';
import 'package:souqi/data/sync/device_repository.dart';
import 'package:souqi/data/sync/client_session.dart';
import 'package:souqi/data/sync/hand_in.dart';
import 'package:souqi/data/sync/hub_change.dart';
import 'package:souqi/data/sync/hub_session.dart';
import 'package:souqi/data/sync/review_list.dart';
import 'package:souqi/data/sync/sync_protocol.dart';
import 'package:souqi/data/sync/sync_outbox.dart';
import 'package:souqi/data/sync/sync_store.dart';
import 'package:souqi/domain/models/cart.dart';
import 'package:souqi/domain/models/currency.dart';
import 'package:souqi/domain/models/customer.dart';
import 'package:souqi/domain/models/debt.dart';
import 'package:souqi/domain/models/expense.dart';
import 'package:souqi/domain/models/invoice.dart';
import 'package:souqi/domain/models/invoice_return.dart';
import 'package:souqi/domain/models/product.dart';
import 'package:souqi/domain/models/voucher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'simulator.dart';

/// WHAT APP 1.4.3 ("1.4d") ADDS, ONE SWITCH EACH.
///
/// The simulator tests of 1.4d were written BEFORE the engine (the owner:
/// "extend the simulator and chaos tests FIRST … then the engine"). The
/// random runs (`sync_chaos_test.dart`, `lease_chaos_test.dart`) put a
/// 1.4d operation into their mix, and check its laws, only when its
/// feature is ON here — so the runs are green on today's engine and each
/// feature is switched on the day its engine lands.
///
/// HOW TO SWITCH ONE ON
///  - for good: add it to [Ops14d.landed] below (one line);
///  - for one run, without touching this file:
///      `set SOUQI_14D=handIn,customerMerge`   (names of [Feature14d])
///      `set SOUQI_14D=all`                    (everything)
///      `set SOUQI_14D=all,-productRelink`     (everything but one)
///
/// `sync_14d_test.dart` does NOT look at the switches: it is the
/// acceptance of 1.4d and is red until the engine exists.
enum Feature14d {
  /// A removed device that comes back hands in everything it had not sent,
  /// once, and is then retired and refused (plan 4.H).
  handIn('handin'),

  /// A counter voids / returns an invoice another device made, or one of
  /// its own the main device already has, holding the main device's claim
  /// (`claim:inv:<uuid>`, plan 4.C).
  corrections('corr'),

  /// A card sale is voided / returned on a counter: the code goes back to
  /// the block of the device that sold it, or is marked used (plan 4.C).
  cardCorrections('corr'),

  /// Customer accounts are made and edited, and renewals sold, on a
  /// counter (plan 4.K).
  accounts('cust'),

  /// Two devices renewed one account while apart: one period per payment,
  /// one consistent chain of renewal invoices (plan 4.K, design §6.7).
  doubleRenewal('cust'),

  /// Two devices made the same customer: review item, merge, undo (plan
  /// 4.K, Q12).
  customerMerge('cust'),

  /// A deleted product made again with the same barcode links back (plan
  /// 4.P).
  productRelink('prod'),

  /// The owner hands a chosen number of cards to one device (plan 4.P).
  cardHandOver('prod'),

  /// The main device starts a new EPOCH in the middle of the day — what a
  /// restore, a promote or a move does to the sync — and every device
  /// RECONCILES at its next connection (plan 4.R): nothing anybody holds
  /// is lost, and the shop converges again.
  reconcile('recon'),

  /// THE MAIN DEVICE CHANGES (plan 4.R second half, `hub_change.dart`): a
  /// counter is PROMOTED while the main device is away (the others follow
  /// it by its code; the old one works on, comes back rounds later, is
  /// told, becomes a counter and hands its key and pool over), and the
  /// main device is MOVED to a connected counter (now and then cut half-way:
  /// exactly one main device afterwards). `sync_chaos_test.dart` only.
  hubChange('hubmove');

  const Feature14d(this.agent);

  /// Who builds its engine.
  final String agent;
}

/// The switches, the names 1.4d gave to what a device remembers, and the
/// calls into engine code THAT DID NOT EXIST when the tests were written.
///
/// EVERY CALL TO A 1.4d API GOES THROUGH HERE, so that the test tree
/// compiles at every moment while eight agents build the engine side by
/// side: a function whose engine is not in the tree yet throws
/// `UnimplementedError('1.4d — waits for agent …')`, which a test shows as
/// its failure. When the engine's file exists, the body becomes the call.
abstract final class Ops14d {
  /// THE FEATURES WHOSE ENGINE IS IN THE TREE AND GREEN. Add a feature
  /// here when its agent reports it built; the two chaos runs then use it
  /// by default.
  ///
  /// 8 Dec: every engine is in the tree and `sync_14d_test.dart` is green
  /// (23/23). What the chaos runs found before a feature landed:
  ///  - `handIn`: a hand-in brought back an invoice the main device had
  ///    deleted (`SOUQI_14D=all` seed 101). The end of every day hands in
  ///    whatever the switch says — that is the app's behaviour now; the
  ///    switch adds a removal in the middle of the day.
  ///  - `accounts` / `doubleRenewal`: seed 100 ended with two standing
  ///    renewals of one account that said the same previous dates; seed
  ///    101 with an account at "never renewed" while four renewals stood
  ///    (a counter took back a renewal whose stored previous dates the main
  ///    device had rewritten meanwhile).
  ///  - `reconcile`: seeds 104 and 105 (`SOUQI_14D=all,-handIn,-accounts,
  ///    -doubleRenewal`, from 104) after a new epoch: a `shift_cash` row of
  ///    a closed shift the reconcile sent down was refused by the device
  ///    ("a closed shift is never edited") and waited for ever; a product
  ///    whose name differed between two devices with the same row_version
  ///    and updated_at (the digests could not see it); a ledger entry
  ///    whose updated_at differed between devices. Fixed by `recon`.
  /// `hubChange` is not here: it is drawn only when asked for by name or by
  /// `all` (`sync_chaos_test.dart`; the day of a seed changes with it).
  static const Set<Feature14d> landed = {
    Feature14d.handIn,
    Feature14d.accounts,
    Feature14d.doubleRenewal,
    Feature14d.corrections,
    Feature14d.cardCorrections,
    Feature14d.customerMerge,
    Feature14d.productRelink,
    Feature14d.cardHandOver,
    Feature14d.reconcile,
  };

  static final Set<Feature14d> enabled = _enabled();

  static Set<Feature14d> _enabled() {
    final out = {...landed};
    final asked = (Platform.environment['SOUQI_14D'] ?? '')
        .split(',')
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty);
    for (final name in asked) {
      if (name == 'all') {
        out.addAll(Feature14d.values);
        continue;
      }
      final off = name.startsWith('-');
      final feature = Feature14d.values.asNameMap()[off ? name.substring(1) : name];
      if (feature == null) {
        throw ArgumentError.value(
          name,
          'SOUQI_14D',
          'not one of ${Feature14d.values.map((f) => f.name).join(', ')}',
        );
      }
      off ? out.remove(feature) : out.add(feature);
    }
    return out;
  }

  static bool on(Feature14d feature) => enabled.contains(feature);

  /// The reason of an expectation that only the 1.4d engine can meet.
  static String waits(Feature14d feature, String what) =>
      '1.4d (${feature.name}) — waits for agent `${feature.agent}`: $what';

  // ---- The names of the plan's registry (`sync_state`, never synced) -----

  /// MAIN DEVICE: device N was removed; how much of its log is here.
  static String goneKey(int deviceNo) => HandInDesk.goneKey(deviceNo);

  /// MAIN DEVICE: device N handed everything in and is refused for good.
  static String retiredKey(int deviceNo) => HandInDesk.retiredKey(deviceNo);

  /// A DEVICE: it learned that it was removed.
  static const String removedKey = RemovedDevice.key;

  /// The kind of a claim on an INVOICE (`CorrectionClaims.invoice`).
  static const String invoiceClaim = CorrectionClaims.invoice;

  /// MAIN DEVICE: `merged:uuid` = that customer was merged into the
  /// customer in the value; `merge:uuid` = the record that undoes it.
  static const String mergedPrefix = CustomerMergeRepository.mergedPrefix;
  static const String mergeRecordPrefix = CustomerMergeRepository.recordPrefix;

  // ---- Hand-in (agent `handin`) -----------------------------------------

  /// THE OWNER REMOVES [device] ON THE MAIN DEVICE — as the Devices screen
  /// does it: with what the main device knows is still on it. The device
  /// itself learns nothing until it connects again. Its number.
  static Future<int> removeDevice(Sim sim, SimDevice device) async {
    final no = (await device.identity()).deviceNo;
    final repository = DeviceRepository(sim.hub.db);
    final known =
        (await repository.devices()).firstWhere((d) => d.deviceNo == no);
    await repository.revoke(no, unsent: known.pendingUploads);
    return no;
  }

  /// Whether the device knows that it was removed from the shop.
  static Future<bool> knowsItWasRemoved(Database device) async {
    final value = await SyncStore(device).read(removedKey);
    return value != null && value != 0;
  }

  /// Whether the main device has retired device [deviceNo].
  static Future<bool> isRetired(Database hub, int deviceNo) async =>
      await SyncStore(hub).read(retiredKey(deviceNo)) != null;

  /// Whether the main device still takes a hand-in from device [deviceNo]
  /// (removed, not retired). After `retire` it is closed: `gone:<N>` is
  /// KEPT (agent `handin`'s choice, not the plan's) as the last line of
  /// the device's log the main device has — every later refusal says it,
  /// so a device whose answer to "retire" was lost learns that nothing of
  /// it is missing.
  static Future<bool> handInOpen(Database hub, int deviceNo) async =>
      await HandInDesk.position(hub, deviceNo) != null;

  /// The "received from a removed device" lines the owner has not
  /// answered, of [deviceNo] (null = of every device), oldest first.
  static Future<List<AuditEntry>> handedIn(Database hub, [int? deviceNo]) async =>
      [
        for (final item in (await ReviewList(hub).items()).reversed)
          if (item.action == AuditAction.syncHandedIn.db &&
              (deviceNo == null || item.details['device'] == deviceNo))
            item,
      ];

  /// "OK for all of «device»": one tap for the whole backlog
  /// (`HandInReview.keepAll` — one transaction, one line of the log).
  /// Returns how many lines it answered.
  static Future<int> keepAllHandedIn(
    Database hub,
    int deviceNo, {
    String approvedBy = 'Owner',
  }) =>
      HandInReview(hub).keepAll(deviceNo, approvedBy: approvedBy);

  // ---- Corrections anywhere (agent `corr`) --------------------------------

  /// The uuid a device must claim before it voids or returns invoice
  /// [invoiceId]; null = it needs none (the main device; a device on its
  /// own; an invoice this device made that the main device has not seen).
  ///
  /// Worked out here from the rule itself, not asked of the repository:
  /// the tests say what must hold, whatever the method is called.
  static Future<String?> invoiceNeedsClaim(Database db, int invoiceId) async {
    if (await SyncRepository(db).role() != DeviceRole.client) return null;
    final rows = await db.query(
      'invoices',
      columns: ['uuid'],
      where: 'id = ?',
      whereArgs: [invoiceId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final uuid = rows.single['uuid'];
    if (await SyncOutbox.isPrivate(db, 'invoices', uuid)) return null;
    return SyncSchema.uuidText(uuid);
  }

  /// WHAT THE VOID / RETURN FLOW OF A COUNTER DOES BEFORE THE REASON AND
  /// THE PIN: asks the main device for the invoice, over one connection,
  /// and takes everything the main device has. Null = go on (the claim is
  /// held, or none is needed); otherwise why not: `offline`, `held` (with
  /// ` by <device>`), `done`, `gone`, `unknown`.
  ///
  /// [ownOnMainDevice]: on an engine that knows no claim for an invoice
  /// (before `corr` lands the main device answers `unknown`) the rule of
  /// 1.4.2 is applied instead — a device corrects its OWN paper while the
  /// main device is on the line. For a test that is about something else
  /// and only needs such a void in its story.
  static Future<String?> claimInvoice(
    Sim sim,
    SimDevice device,
    String invoiceUuid, {
    bool connected = true,
    bool ownOnMainDevice = false,
  }) async {
    final rows = await device.db.query(
      'invoices',
      columns: ['id', 'invoice_no'],
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(invoiceUuid)],
      limit: 1,
    );
    if (rows.isEmpty) return 'gone';
    if (await invoiceNeedsClaim(device.db, rows.single['id']! as int) == null) {
      return null;
    }
    if (!connected) return 'offline';
    final answer = await sim.ask(
      device,
      'claim',
      {'kind': invoiceClaim, 'uuid': invoiceUuid},
      true,
    );
    if (answer == null) return 'offline';
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (answer['ok'] != 1) {
      final own = (rows.single['invoice_no']! as int) ~/ SyncSchema.numberSpan ==
          (await device.identity()).deviceNo;
      if (ownOnMainDevice && own && answer['why'] == 'unknown') {
        await SyncStore(device.db).write(SyncStore.hubLiveAt, stamp);
        return null;
      }
      final by = answer['by'];
      return '${answer['why']}${by == null ? '' : ' by $by'}';
    }
    await CorrectionClaims.take(device.db, invoiceClaim, invoiceUuid);
    // The simulator opens one connection per question; for the app the
    // connection that gave the claim is still open.
    await SyncStore(device.db).write(SyncStore.hubLiveAt, stamp);
    return null;
  }

  /// The connection of [claimInvoice] is over: the device is on its own
  /// again (the app notes it when the link closes).
  static Future<void> hangUp(SimDevice device) =>
      SyncStore(device.db).write(SyncStore.hubLiveAt, null);

  /// THE END OF A CORRECTION on [device], [done] or not: the connection is
  /// over ([hangUp]) — and a counter that was given the invoice and then
  /// did not correct it (the app's own rules said no: too old, nothing
  /// left to return) lets go of it, as the cashier closing the dialog
  /// does.
  static Future<void> endOfCorrection(
    Sim sim,
    SimDevice device,
    String invoiceUuid, {
    required bool done,
  }) async {
    await hangUp(device);
    if (done) return;
    if (await SyncRepository(device.db).role() != DeviceRole.client) return;
    if (await CorrectionClaims.holds(device.db, invoiceClaim, invoiceUuid)) {
      await letGoOfInvoice(sim, device, invoiceUuid);
    }
  }

  /// The cashier stopped half-way: the device lets go of the invoice and
  /// tells the main device ([told] false: that message never arrives — the
  /// device's next greeting says it).
  static Future<void> letGoOfInvoice(
    Sim sim,
    SimDevice device,
    String invoiceUuid, {
    bool told = true,
  }) async {
    await CorrectionClaims.done(device.db, invoiceClaim, invoiceUuid);
    if (told) {
      await sim.ask(
        device,
        'release',
        {'kind': invoiceClaim, 'uuid': invoiceUuid},
      );
    }
  }

  /// MAIN DEVICE: the device that holds the claim on [invoiceUuid]; null =
  /// nobody.
  static Future<int?> invoiceClaimHolder(Database hub, String invoiceUuid) =>
      CorrectionClaims.holder(hub, invoiceClaim, invoiceUuid);

  // ---- Customers (agent `cust`) -----------------------------------------

  /// `CustomerMergeRepository(hub).merge(keepId:, mergeId:, approvedBy:)`.
  static Future<void> mergeCustomers(
    Database hub, {
    required int keepId,
    required int mergeId,
    String approvedBy = 'Owner',
  }) =>
      CustomerMergeRepository(hub)
          .merge(keepId: keepId, mergeId: mergeId, approvedBy: approvedBy);

  /// `CustomerMergeRepository(hub).undo(mergedId)`.
  static Future<void> undoCustomerMerge(
    Database hub,
    int mergedId, {
    String approvedBy = 'Owner',
  }) =>
      CustomerMergeRepository(hub).undo(mergedId, approvedBy: approvedBy);

  /// THE OWNER'S ANSWER TO "these two customers look like one" on the
  /// review list: [merge] = "They are one — merge" (ONE TAP; the customer
  /// that was here first is kept), otherwise "They are two people".
  static Future<void> answerTwin(
    Database hub,
    AuditEntry item, {
    required bool merge,
    String approvedBy = 'Owner',
  }) async {
    expect(item.action, AuditAction.syncCustomerTwin.db);
    final list = ReviewList(hub);
    if (!merge) {
      await list.keep(item, approvedBy: approvedBy);
      return;
    }
    // The list's own "put it right" when `cust` built the tap that way…
    if (ReviewList.canRestore(item)) {
      expect(
        await list.restore(item, approvedBy: approvedBy),
        ReviewRestore.done,
        reason: 'the two customers are merged with one tap',
      );
      return;
    }
    // …otherwise the merge itself, then the line is answered.
    final keep = await _customerId(hub, item.details['other']);
    final gone = await _customerId(hub, item.details['row']);
    expect(keep, isNotNull, reason: 'the customer that was here: $item');
    expect(gone, isNotNull, reason: 'the customer that arrived: $item');
    await mergeCustomers(hub, keepId: keep!, mergeId: gone!, approvedBy: approvedBy);
    await list.keep(item, approvedBy: approvedBy);
  }

  static Future<int?> _customerId(Database db, Object? uuid) async {
    if (uuid is! String) return null;
    final rows = await db.query(
      'customers',
      columns: ['id'],
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(uuid)],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['id'] as int?;
  }

  /// MAIN DEVICE: merged customer (uuid) → the customer it was merged
  /// into (uuid).
  static Future<Map<String, String>> mergedCustomers(Database hub) async => {
        for (final MapEntry(:key, :value)
            in (await SyncStore(hub).readPrefix(mergedPrefix)).entries)
          key.substring(mergedPrefix.length):
              value is String ? value : SyncSchema.uuidText(value),
      };

  /// MAIN DEVICE: the merged customers whose merge can still be undone.
  static Future<List<String>> undoableMerges(Database hub) async => [
        for (final key
            in (await SyncStore(hub).readPrefix(mergeRecordPrefix)).keys)
          key.substring(mergeRecordPrefix.length),
      ];

  // ---- Products and cards (agent `prod`) --------------------------------

  /// `CodeLeases(hub).handOver(deviceNo, productId:, count:, approvedBy:)`:
  /// how many cards the main device could hand.
  static Future<int> handOverCards(
    Database hub,
    int deviceNo, {
    required int productId,
    required int count,
    String approvedBy = 'Owner',
  }) =>
      CodeLeases(hub).handOver(
        deviceNo,
        productId: productId,
        count: count,
        approvedBy: approvedBy,
      );

  /// "Bring «name» back" on a `SYNC_SOLD_DELETED` line of the review list.
  static Future<void> bringProductBack(
    Database hub,
    AuditEntry item, {
    String approvedBy = 'Owner',
  }) async {
    expect(item.action, AuditAction.syncSoldDeleted.db);
    if (!ReviewList.canRestore(item)) {
      throw UnimplementedError(
        waits(
          Feature14d.productRelink,
          '"Bring it back" on a product that was deleted and sold',
        ),
      );
    }
    expect(
      await ReviewList(hub).restore(item, approvedBy: approvedBy),
      ReviewRestore.done,
      reason: 'the deleted product is back',
    );
  }
}

/// A sale as the till that made it knows it.
class SimSale {
  const SimSale(this.uuid, this.invoice, this.device);

  /// The same on every device.
  final String uuid;
  final Invoice invoice;
  final SimDevice device;

  int get id => invoice.id!;
  int get invoiceNo => invoice.invoiceNo;
  int get totalMinor => invoice.totalMinor;
}

/// The correction a device was not allowed to begin (see
/// [Ops14d.claimInvoice]).
class CorrectionNotNow implements Exception {
  const CorrectionNotNow(this.why);

  final String why;

  @override
  String toString() => 'CorrectionNotNow: $why';
}

/// THE TILL OF ANY DEVICE OF THE SIMULATOR: what a cashier does, through
/// the app's own repositories — the very transactions the buttons run —
/// with every row named by its uuid, so that a test can say "Counter 3
/// voids the sale Counter 2 made".
///
/// The shop sells in one currency (SYP, no decimals): an amount in a test
/// is what a person would read.
class SimShop {
  SimShop(this.sim);

  final Sim sim;

  static final CurrencyContext ctx = CurrencyContext.of(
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

  static int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  // ---- Rows by uuid --------------------------------------------------------

  static Future<String> uuidOf(Database db, String table, int id) async =>
      SyncSchema.uuidText(
        (await db.query(table, columns: ['uuid'], where: 'id = ?', whereArgs: [id]))
            .single['uuid'],
      );

  /// The row [uuid] of [table] as [device] holds it; null = it does not.
  static Future<Map<String, Object?>?> row(
    SimDevice device,
    String table,
    String uuid,
  ) async {
    final rows = await device.db.query(
      table,
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(uuid)],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  static Future<int?> idOf(SimDevice device, String table, String uuid) async =>
      (await row(device, table, uuid))?['id'] as int?;

  static Future<int> _id(SimDevice device, String table, String uuid) async {
    final id = await idOf(device, table, uuid);
    if (id == null) {
      fail('${device.name} does not hold $table $uuid');
    }
    return id;
  }

  // ---- The catalog ---------------------------------------------------------

  /// A product made on [device]. Its uuid.
  Future<String> product(
    SimDevice device,
    String name, {
    int price = 1000,
    String? barcode,
    String? code,
    bool service = false,
    bool cards = false,
  }) async {
    final now = _now();
    final id = await device.db.insert('products', {
      'name': name,
      'name_norm': normalizeName(name),
      'code': code,
      'barcode': barcode,
      'kind': service || cards ? 'SERVICE' : 'GOODS',
      'price_minor': price,
      'currency_code': 'SYP',
      'sold_from_code_stock': cards ? 1 : 0,
      'created_at': now,
      'updated_at': now,
    });
    return uuidOf(device.db, 'products', id);
  }

  /// A customer made on [device] through the app's own repository (the
  /// search forms of the name and the phone are the app's). Its uuid.
  Future<String> customer(SimDevice device, String name, {String? phone}) async {
    final id = await CustomerRepository(device.db)
        .insert(Customer(name: name, phone: phone));
    return uuidOf(device.db, 'customers', id);
  }

  /// A card / account of [customer], made on [device]. Its uuid.
  Future<String> account(
    SimDevice device,
    String customer,
    String number, {
    int? renewalDays = 30,
    String? package,
    DateTime? lastRenewalAt,
    DateTime? nextDueAt,
  }) async {
    final id = await CustomerRepository(device.db).insertAccount(
      CustomerAccount(
        customerId: await _id(device, 'customers', customer),
        accountNumber: number,
        renewalDays: renewalDays,
        lastRenewalAt: lastRenewalAt,
        nextDueAt: nextDueAt,
        defaultProductId:
            package == null ? null : await _id(device, 'products', package),
      ),
    );
    return uuidOf(device.db, 'customer_accounts', id);
  }

  // ---- Selling -------------------------------------------------------------

  /// A SALE on [device] — the app's own, asking nobody: [items] is product
  /// (uuid) → how many. [customer] with [paid] = what was paid now, the
  /// rest goes onto the account ([paid] null = paid in full, the ledger is
  /// not touched); [account] = the customer's card it renews.
  Future<SimSale> sell(
    SimDevice device,
    Map<String, int> items, {
    String? customer,
    int? paid,
    String? account,
    DateTime? at,
  }) async {
    var cart = const Cart();
    for (final MapEntry(key: uuid, value: qty) in items.entries) {
      final product = await row(device, 'products', uuid);
      if (product == null) fail('${device.name} does not hold product $uuid');
      cart = cart.add(
        CartLine(
          productId: product['id']! as int,
          name: product['name']! as String,
          kind: product['kind'] == 'SERVICE'
              ? ProductKind.service
              : ProductKind.goods,
          unitPriceMinor: product['price_minor']! as int,
          priceCurrencyCode: 'SYP',
          qtyThousandths: qty * 1000,
          codeStock: product['sold_from_code_stock'] == 1,
        ),
      );
    }
    final buyer =
        customer == null ? null : await row(device, 'customers', customer);
    if (customer != null && buyer == null) {
      fail('${device.name} does not hold customer $customer');
    }
    final card =
        account == null ? null : await row(device, 'customer_accounts', account);
    if (account != null && card == null) {
      fail('${device.name} does not hold account $account');
    }
    final saved = await InvoiceRepository(device.db, codeCipher: device.cipher)
        .save(
      Invoice.fromCart(
        cart: cart,
        ctx: ctx,
        createdAt: (at ?? DateTime.now().add(device.clockSkew)).toUtc(),
        customerId: buyer?['id'] as int?,
        customerName: buyer?['name'] as String?,
        customerPhone: buyer?['phone'] as String?,
        accountId: card?['id'] as int?,
        accountNumber: card?['account_number'] as String?,
      ),
      payment: paid == null ? null : SalePayment(paidMinor: paid),
    );
    return SimSale(
      await uuidOf(device.db, 'invoices', saved.id!),
      saved,
      device,
    );
  }

  // ---- Correcting ----------------------------------------------------------

  InvoiceCorrectionRepository _corrections(SimDevice device) =>
      InvoiceCorrectionRepository(device.db, codeCipher: device.cipher);

  Future<void> _mayCorrect(
    SimDevice device,
    String invoice, {
    required bool connected,
    required bool ownOnMainDevice,
  }) async {
    final why = await Ops14d.claimInvoice(
      sim,
      device,
      invoice,
      connected: connected,
      ownOnMainDevice: ownOnMainDevice,
    );
    if (why != null) throw CorrectionNotNow(why);
  }

  /// [device] VOIDS the invoice [invoice] — whoever made it: first the
  /// main device's yes when one is needed ([Ops14d.claimInvoice]; without
  /// it [CorrectionNotNow]), then the app's own void.
  Future<void> voidSale(
    SimDevice device,
    String invoice, {
    String reason = 'wrong customer',
    CodeDisposal codes = CodeDisposal.voidCode,
    bool connected = true,
    bool ownOnMainDevice = false,
  }) async {
    await _mayCorrect(
      device,
      invoice,
      connected: connected,
      ownOnMainDevice: ownOnMainDevice,
    );
    var done = false;
    try {
      await _corrections(device).voidInvoice(
        await _id(device, 'invoices', invoice),
        reason: reason,
        codes: codes,
      );
      done = true;
    } finally {
      await Ops14d.endOfCorrection(sim, device, invoice, done: done);
    }
  }

  /// [device] takes back [lines] of the invoice [invoice] (the line's
  /// place on the invoice → how many), whoever made it. The cards of a
  /// returned card line are returned by their codes, each [codes].
  Future<InvoiceReturn> returnOf(
    SimDevice device,
    String invoice,
    Map<int, int> lines, {
    RefundMethod method = RefundMethod.cash,
    CodeDisposal codes = CodeDisposal.voidCode,
    bool connected = true,
    bool ownOnMainDevice = false,
  }) async {
    await _mayCorrect(
      device,
      invoice,
      connected: connected,
      ownOnMainDevice: ownOnMainDevice,
    );
    var done = false;
    try {
      final repository = _corrections(device);
      final id = await _id(device, 'invoices', invoice);
      final returnable = await repository.returnableLines(id);
      if (lines.keys.any((index) => index >= returnable.length)) {
        // Everything of that line was brought back already: the screen
        // offers nothing to return.
        throw const CorrectionNotNow('nothing left to return');
      }
      final saved = await repository.saveReturn(
        ReturnDraft(
          invoiceId: id,
          method: method,
          reason: 'brought back',
          lines: [
            for (final MapEntry(key: index, value: qty) in lines.entries)
              ReturnLineRequest(
                invoiceItemId: returnable[index].item.id!,
                qtyThousandths: qty * 1000,
                codes: {
                  for (final code in returnable[index].codes.take(qty))
                    code.id: codes,
                },
              ),
          ],
        ),
      );
      done = true;
      return saved;
    } finally {
      await Ops14d.endOfCorrection(sim, device, invoice, done: done);
    }
  }

  // ---- Money that is not a sale ------------------------------------------

  /// [customer] pays [amount]: a receipt of [device].
  Future<DebtEntry> pay(SimDevice device, String customer, int amount) async =>
      DebtRepository(device.db).recordPayment(
        customerId: await _id(device, 'customers', customer),
        amountMinor: amount,
        currencyCode: 'SYP',
        currencyDecimals: 0,
        baseCode: 'SYP',
        baseDecimals: 0,
      );

  /// A debt with no invoice behind it.
  Future<DebtEntry> lend(SimDevice device, String customer, int amount) async =>
      DebtRepository(device.db).addManualDebt(
        customerId: await _id(device, 'customers', customer),
        amountBaseMinor: amount,
        note: 'cash loan',
      );

  /// An expense of [amount] in the category [category] (uuid).
  Future<String> spend(SimDevice device, String category, int amount) async {
    final id = await ExpenseRepository(device.db).add(
      ExpenseDraft(
        categoryId: await _id(device, 'expense_categories', category),
        amountMinor: amount,
        currencyCode: 'SYP',
        spentAt: DateTime.now(),
      ),
    );
    return uuidOf(device.db, 'expenses', id);
  }

  // ---- What a device's books say -----------------------------------------

  /// What [customer] owes as [device] knows it.
  Future<int> owes(SimDevice device, String customer) async =>
      ((await device.db.rawQuery(
        'SELECT COALESCE(SUM(d.direction * d.amount_base_minor), 0) AS b '
        'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
        'WHERE c.uuid = ?',
        [SyncSchema.uuidFromText(customer)],
      ))
              .first['b']! as int);

  /// Customer (uuid) → what they owe, for every customer [device] holds.
  static Future<Map<String, int>> balances(Database db) async => {
        for (final row in await db.rawQuery(
          'SELECT c.uuid, COALESCE(SUM(d.direction * d.amount_base_minor), 0) '
          'AS balance FROM customers c LEFT JOIN debt_transactions d '
          'ON d.customer_id = c.id GROUP BY c.id',
        ))
          SyncSchema.uuidText(row['uuid']): row['balance']! as int,
      };

  static Future<int> _int(Database db, String sql) async =>
      ((await db.rawQuery(sql)).first.values.first as int?) ?? 0;

  /// THE MONEY OF THE SHOP AS ONE DEVICE'S DATABASE HOLDS IT — every
  /// figure a report is made of, in whole pounds. Two devices that hold
  /// the same shop give the same map, and a test writes it down exactly.
  ///
  ///  - `sales` / `sold`: the invoices that stand (not voided) and their
  ///    total; `voided`: how many were voided;
  ///  - `returns` / `refunded`: return documents and what they gave back;
  ///  - `owed`: what all customers owe together; `ledger`: its entries;
  ///  - `expenses`: what was spent;
  ///  - `cash_in` / `cash_out`: the drawer movements of the shifts;
  ///    `shifts`: how many shifts, `counted`: what closing them counted;
  ///  - `cards`: the card codes that are sold.
  static Future<Map<String, int>> money(Database db) async => {
        'sales': await _int(
          db,
          'SELECT COUNT(*) FROM invoices WHERE voided_at IS NULL',
        ),
        'sold': await _int(
          db,
          'SELECT COALESCE(SUM(total_base_minor), 0) FROM invoices '
          'WHERE voided_at IS NULL',
        ),
        'voided': await _int(
          db,
          'SELECT COUNT(*) FROM invoices WHERE voided_at IS NOT NULL',
        ),
        'returns': await _int(db, 'SELECT COUNT(*) FROM invoice_returns'),
        'refunded': await _int(
          db,
          'SELECT COALESCE(SUM(refund_base_minor), 0) FROM invoice_returns',
        ),
        'owed': await _int(
          db,
          'SELECT COALESCE(SUM(direction * amount_base_minor), 0) '
          'FROM debt_transactions',
        ),
        'ledger': await _int(db, 'SELECT COUNT(*) FROM debt_transactions'),
        'expenses': await _int(
          db,
          'SELECT COALESCE(SUM(amount_base_minor), 0) FROM expenses',
        ),
        'cash_in': await _int(
          db,
          'SELECT COALESCE(SUM(amount_minor), 0) FROM cash_movements '
          "WHERE kind = 'IN'",
        ),
        'cash_out': await _int(
          db,
          'SELECT COALESCE(SUM(amount_minor), 0) FROM cash_movements '
          "WHERE kind = 'OUT'",
        ),
        'shifts': await _int(db, 'SELECT COUNT(*) FROM shifts'),
        'counted': await _int(
          db,
          'SELECT COALESCE(SUM(counted_minor), 0) FROM shift_cash',
        ),
        'cards': await _int(
          db,
          "SELECT COUNT(*) FROM voucher_codes WHERE status = 'SOLD'",
        ),
      };
}

/// One document as the device that made it wrote it.
class BookEntry {
  BookEntry(this.maker, this.fixed, {this.invoice});

  /// The device it was first seen on.
  final SimDevice maker;

  /// What of it never changes, whoever touches it afterwards.
  final Map<String, Object?> fixed;

  /// A return: the invoice (uuid) it takes back — it goes when its invoice
  /// is deleted.
  final String? invoice;
}

/// "MONEY MUST NEVER VANISH": THE TEST'S OWN BOOK OF EVERY DOCUMENT ANY
/// DEVICE EVER COMMITTED — kept outside every database, written the moment
/// a device has made something ([note]), whether it ever syncs or not.
///
/// What must hold once the shop is at rest ([expectOnMainDevice]):
///  - every sale, return, ledger entry, expense, shift and drawer movement
///    in the book is on the main device, once, with the money it was made
///    with — unless the owner deleted it, or its device is away with it
///    (removed, not back yet);
///  - what all customers owe together is the sum of the ledger entries in
///    the book (a merge of two customers MOVES a balance: the pair of
///    entries it writes adds up to nothing).
class ShopBooks {
  static const List<String> tables = [
    'invoices',
    'invoice_returns',
    'debt_transactions',
    'expenses',
    'shifts',
    'cash_movements',
  ];

  static const Map<String, String> _scan = {
    'invoices': 'SELECT uuid, invoice_no, total_minor, total_base_minor, '
        'created_at FROM invoices',
    'invoice_returns': 'SELECT r.uuid, r.return_no, r.refund_base_minor, '
        'i.uuid AS _invoice FROM invoice_returns r '
        'JOIN invoices i ON i.id = r.invoice_id',
    // Whose entry, which way, how much: a ledger entry is never changed.
    // `_merge` marks what a merge of two customers (or its undo) wrote.
    'debt_transactions': 'SELECT d.uuid, c.uuid AS customer, d.type, '
        'd.direction, d.amount_base_minor, d.receipt_no, '
        "(d.type = 'ADJUSTMENT' OR o.type = 'ADJUSTMENT') AS _merge "
        'FROM debt_transactions d JOIN customers c ON c.id = d.customer_id '
        'LEFT JOIN debt_transactions o ON o.id = d.reverses_id',
    'expenses': 'SELECT uuid, amount_base_minor FROM expenses',
    'shifts': 'SELECT uuid, shift_no, opened_device_id, opened_at FROM shifts',
    'cash_movements': 'SELECT uuid, kind, amount_minor, currency_code '
        'FROM cash_movements',
  };

  /// Table → uuid → the document.
  final Map<String, Map<String, BookEntry>> made = {
    for (final table in tables) table: {},
  };

  /// Writes down what [device] holds and the book does not know yet. Call
  /// it whenever a device has done something, BEFORE it syncs: what is new
  /// on a device then is what that device made.
  Future<void> note(SimDevice device) async {
    for (final table in tables) {
      final known = made[table]!;
      for (final row in await device.db.rawQuery(_scan[table]!)) {
        final uuid = SyncSchema.uuidText(row['uuid']);
        if (known.containsKey(uuid)) continue;
        known[uuid] = BookEntry(
          device,
          {
            for (final MapEntry(:key, :value) in row.entries)
              if (key != 'uuid' && !key.startsWith('_'))
                key: value is List<int> ? SyncSchema.uuidText(value) : value,
            if (row['_merge'] == 1) '_merge': 1,
          },
          invoice: row.containsKey('_invoice')
              ? SyncSchema.uuidText(row['_invoice'])
              : null,
        );
      }
    }
  }

  int count(String table) => made[table]!.length;

  /// The documents [device] made.
  Iterable<MapEntry<String, BookEntry>> of(SimDevice device, String table) =>
      made[table]!.entries.where((entry) => entry.value.maker == device);

  static Future<Map<String, Map<String, Object?>>> _held(
    Database db,
    String table,
  ) async =>
      {
        for (final row in await db.rawQuery(_scan[table]!))
          SyncSchema.uuidText(row['uuid']): {
            for (final MapEntry(:key, :value) in row.entries)
              if (key != 'uuid' && !key.startsWith('_'))
                key: value is List<int> ? SyncSchema.uuidText(value) : value,
          },
      };

  /// EVERY DOCUMENT IN THE BOOK IS ON THE MAIN DEVICE, ONCE, AS IT WAS
  /// MADE.
  ///
  /// [away]: devices that are removed and have not come back — what they
  /// made and never sent cannot be there yet. [deletedInvoices] /
  /// [deletedExpenses]: what an owner deleted on purpose (uuids); a return
  /// goes with its invoice. [deletedReturns]: the returns such a delete
  /// took along. One of them may be missing while its invoice is on the
  /// main device ONLY when the review list says so: an owner deleted the
  /// invoice on the old main device while a counter was promoted, another
  /// device held it, and the old main device's hand-in keeps the invoice —
  /// its `SYNC_DELETE_KEPT` line must name that return (app 1.4.4; until
  /// then seed 1058 of `SOUQI_14D=all` was excused without a word). A
  /// return that was never deleted is never excused. [apart]: the old main
  /// device while it is away
  /// (`Feature14d.hubChange`) — what only it holds is excused until it is
  /// back.
  Future<void> expectOnMainDevice(
    Sim sim, {
    Set<SimDevice> away = const {},
    Set<String> deletedInvoices = const {},
    Set<String> deletedExpenses = const {},
    Set<String> deletedReturns = const {},
    SimDevice? apart,
    String when = '',
  }) async {
    final hub = sim.hub.db;
    // How many rows of a table the main device says it did not take
    // (`SYNC_DROPPED` — never a sale).
    final dropped = <String, int>{};
    for (final row in await hub.query(
      'audit_log',
      columns: ['details'],
      where: 'action = ?',
      whereArgs: [AuditAction.syncDropped.db],
    )) {
      final details = '${row['details']}';
      for (final table in tables) {
        if (details.contains('"table":"$table"')) {
          dropped[table] = (dropped[table] ?? 0) + 1;
        }
      }
    }
    // The returns the review list says a kept invoice lost (invoice uuid →
    // return numbers): `SYNC_DELETE_KEPT`.
    final keptLost = <String, Set<Object?>>{};
    for (final row in await hub.query(
      'audit_log',
      columns: ['details'],
      where: 'action = ?',
      whereArgs: [AuditAction.syncDeleteKept.db],
    )) {
      final details = jsonDecode('${row['details']}');
      if (details is! Map || details['row'] is! String) continue;
      final lost = keptLost.putIfAbsent(details['row'] as String, () => {});
      for (final r in (details['returns'] as List?) ?? const []) {
        if (r is Map) lost.add(r['return_no']);
      }
    }
    var owedInBook = 0;
    for (final table in tables) {
      final held = await _held(hub, table);
      final missing = <String>[];
      for (final MapEntry(key: uuid, value: entry) in made[table]!.entries) {
        final here = held[uuid];
        if (here == null) {
          if (table == 'invoices' && deletedInvoices.contains(uuid)) continue;
          if (table == 'expenses' && deletedExpenses.contains(uuid)) continue;
          if (table == 'invoice_returns' &&
              deletedReturns.contains(uuid) &&
              (await SimShop.row(sim.hub, 'invoices', entry.invoice!) ==
                      null ||
                  (keptLost[entry.invoice] ?? const {})
                      .contains(entry.fixed['return_no']))) {
            continue;
          }
          if (entry.invoice != null && deletedInvoices.contains(entry.invoice)) {
            continue;
          }
          if (away.contains(entry.maker)) continue;
          // (What only the old main device, away, holds — a hand-in it took,
          // a push the promoted device never pulled — comes with it.)
          if (apart != null && await SimShop.row(apart, table, uuid) != null) {
            continue;
          }
          // Deleted there, with its invoice, while it was away — after the
          // return had come to it and to nobody else (chaos 31502). Once it
          // is back, the review list must name it (above).
          if (apart != null &&
              table == 'invoice_returns' &&
              deletedReturns.contains(uuid) &&
              await SimShop.row(apart, 'invoices', entry.invoice!) == null) {
            continue;
          }
          missing.add('$uuid of ${entry.maker.name}: ${entry.fixed}');
          continue;
        }
        if (table == 'invoices') {
          expect(deletedInvoices.contains(uuid), isFalse,
              reason: '$when — sale ${entry.fixed['invoice_no']} was deleted');
        }
        expect(
          here,
          {
            for (final MapEntry(:key, :value) in entry.fixed.entries)
              if (!key.startsWith('_')) key: value,
          },
          reason: '$when — $table $uuid of ${entry.maker.name} is on the '
              'main device as it was made',
        );
        if (table == 'debt_transactions' && entry.fixed['_merge'] != 1) {
          owedInBook += (entry.fixed['direction']! as int) *
              (entry.fixed['amount_base_minor']! as int);
        }
      }
      // A sale is never dropped; anything else only with a note that says
      // so.
      final excused = table == 'invoices' ? 0 : dropped[table] ?? 0;
      expect(
        missing.length,
        lessThanOrEqualTo(excused),
        reason: '$when — MONEY VANISHED: $table made on a device and not on '
            'the main device (the main device noted $excused dropped):\n'
            '${missing.take(8).join('\n')}',
      );
    }
    // What a merge wrote adds up to nothing: the customers together owe
    // what the entries that are NOT a merge's say.
    if ((dropped['debt_transactions'] ?? 0) == 0 && away.isEmpty) {
      final owed = await SimShop._int(
        hub,
        'SELECT COALESCE(SUM(direction * amount_base_minor), 0) '
        'FROM debt_transactions',
      );
      expect(owed, owedInBook,
          reason: '$when — what all customers owe together is what was '
              'sold on credit, lent and paid: a merge moves a balance, it '
              'never makes or loses money');
    }
  }

  /// A MERGED-AWAY CUSTOMER OWES NOTHING AND NOTHING POINTS AT IT (ledger
  /// entries stay where they were written — they are never re-pointed —
  /// and are brought to zero by the merge's own entry).
  static Future<void> expectMergedAreEmpty(
    Sim sim,
    Iterable<SimDevice> devices, {
    String when = '',
  }) async {
    final merged = await Ops14d.mergedCustomers(sim.hub.db);
    if (merged.isEmpty) return;
    for (final device in [sim.hub, ...devices]) {
      final balances = await SimShop.balances(device.db);
      for (final MapEntry(key: gone, value: kept) in merged.entries) {
        final reason = '$when — ${device.name}: customer $gone was merged '
            'into $kept';
        final id = await SimShop.idOf(device, 'customers', gone);
        if ((balances[gone] ?? 0) != 0 && id != null) {
          // What it owes, entry by entry — for whoever chases it.
          final entries = await device.db.rawQuery(
            'SELECT lower(hex(uuid)) AS uuid, type, direction, '
            'amount_base_minor, invoice_no, receipt_no, reverses_id, '
            'device_id, row_version, created_at FROM debt_transactions '
            'WHERE customer_id = ? ORDER BY id',
            [id],
          );
          fail('$reason and owes ${balances[gone]}:\n'
              '${entries.map((e) => '  $e').join('\n')}');
        }
        expect(balances[gone] ?? 0, 0, reason: '$reason and owes nothing');
        if (id == null) continue;
        // (Special prices are COPIED to the kept customer where it has
        // none — agent `cust`'s choice: the merged one keeps its own rows,
        // which an undo needs, and nobody sells to a switched-off customer.
        // They are no money.)
        for (final (table, column) in const [
          ('invoices', 'customer_id'),
          ('invoice_returns', 'customer_id'),
          ('customer_accounts', 'customer_id'),
          ('voucher_codes', 'sold_customer_id'),
        ]) {
          expect(
            await device.db.query(table,
                columns: ['id'], where: '"$column" = ?', whereArgs: [id]),
            isEmpty,
            reason: '$reason: no row of $table points at it',
          );
        }
        expect(
          (await SimShop.row(device, 'customers', gone))!['is_active'],
          0,
          reason: '$reason and is switched off',
        );
      }
    }
  }

  /// THE RENEWALS OF EVERY ACCOUNT FORM ONE CHAIN THAT ENDS AT THE
  /// ACCOUNT'S DATES (on [db]). Of the renewal invoices that stand (not
  /// voided, not taken back, with their previous dates stored):
  ///  - no two say the same previous dates — two that do were made without
  ///    knowing of each other, and the main device must have put one after
  ///    the other ("one period per payment");
  ///  - each but one was made "after" another one of them (its previous
  ///    last-renewal date is that one's own date), nobody is followed by
  ///    two;
  ///  - and the account's last renewal is the one nobody follows.
  /// Then voiding any of them, in any order, lands on the right dates.
  static Future<void> expectRenewalChains(Database db, {String when = ''}) async {
    final accounts = await db.query('customer_accounts');
    for (final account in accounts) {
      final standing = await db.rawQuery(
        'SELECT i.invoice_no, i.created_at, i.prev_last_renewal_at, '
        'i.prev_next_due_at FROM invoices i '
        'WHERE i.account_id = ? AND i.voided_at IS NULL '
        'AND i.renewal_undone = 0 AND i.renewal_prev_stored = 1 '
        'AND EXISTS (SELECT 1 FROM invoice_items t '
        "WHERE t.invoice_id = i.id AND t.kind = 'SERVICE') "
        'ORDER BY i.created_at, i.invoice_no',
        [account['id']],
      );
      if (standing.isEmpty) continue;
      final reason = '$when — account ${account['account_number']} '
          '(last renewal ${account['last_renewal_at']}, due '
          '${account['next_due_at']}), its renewals: $standing';
      final dates = {for (final row in standing) row['created_at']};
      final after = <Object?>[];
      for (final row in standing) {
        after.add('${row['prev_last_renewal_at']}/${row['prev_next_due_at']}');
      }
      expect(after.toSet(), hasLength(after.length),
          reason: 'two renewals say the same previous dates: $reason');
      final followed = <Object?>{};
      var roots = 0;
      for (final row in standing) {
        final previous = row['prev_last_renewal_at'];
        if (dates.contains(previous) && previous != row['created_at']) {
          expect(followed.add(previous), isTrue,
              reason: 'two renewals follow the same one: $reason');
        } else {
          roots++;
        }
      }
      expect(roots, 1, reason: 'one renewal is the first: $reason');
      final ends = dates.difference(followed);
      expect(ends, hasLength(1), reason: 'one renewal is the last: $reason');
      expect(account['last_renewal_at'], ends.single,
          reason: 'the account stands where its last renewal left it: '
              '$reason');
    }
  }
}

/// THE 1.4d PART OF A RANDOM DAY (`sync_chaos_test.dart`): what app 1.4.3
/// lets a shop do that 1.4.2 did not, one step at a time, each kind only
/// when its feature is switched on (`Ops14d.on`) — and THE LAWS OF MONEY
/// that must hold whatever happened ([expectAtRest]), which are checked in
/// every run, switched on or not.
///
/// Everything here goes through the app's own repositories (a sale is the
/// sale button's transaction, a void is the void's), because the laws are
/// about what those transactions write. What a step is refused by the
/// app's own rules ("not now", "too old", "connect to the main device")
/// is noted in the story and is no failure; anything else is.
class Chaos14d {
  Chaos14d(this.sim, this.random, this.say);

  final Sim sim;
  final Random random;

  /// A line for the story of the run.
  final void Function(String line) say;

  late final SimShop shop = SimShop(sim);

  /// Every document any device ever committed.
  final ShopBooks books = ShopBooks();

  /// The sales made through the app's own sale: uuid → who made it.
  final Map<String, SimDevice> realSales = {};

  /// The sales a device voided through the app's own void: uuid → who.
  final Map<String, SimDevice> voided = {};

  /// How many steps of each kind did something (`SOUQI_CHAOS_STATS=1`).
  final Map<String, int> done = {};

  /// Barcodes of products the main device deleted, to be made again.
  final List<String> _goneBarcodes = [];

  int _serial = 0;

  String _tag() => 'd${_serial++}x${random.nextInt(1 << 16).toRadixString(36)}';

  static bool _on(Feature14d feature) => Ops14d.on(feature);

  /// Whether any step of 1.4d is switched on (without one, a run draws
  /// exactly the random numbers it drew before 1.4d).
  static bool get any => Ops14d.enabled.any((feature) =>
      feature != Feature14d.handIn &&
      feature != Feature14d.cardCorrections &&
      feature != Feature14d.cardHandOver &&
      feature != Feature14d.hubChange);

  Future<List<Map<String, Object?>>> _rows(
    SimDevice device,
    String sql, [
    List<Object?> args = const [],
  ]) =>
      device.db.rawQuery(sql, args);

  T? _one<T>(List<T> of) => of.isEmpty ? null : of[random.nextInt(of.length)];

  /// ONE STEP of [device] — a counter or the main device.
  Future<void> step(SimDevice device) async {
    final hub = device == sim.hub;
    final steps = <(String, Future<String?> Function())>[
      ('sale', () => _sell(device)),
      if (_on(Feature14d.corrections)) ...[
        ('correction', () => _correct(device)),
        ('correction', () => _correct(device)),
      ],
      if (_on(Feature14d.accounts)) ...[
        ('account', () => _account(device)),
        ('renewal', () => _renew(device)),
        ('renewal', () => _renew(device)),
      ],
      if (_on(Feature14d.customerMerge)) ...[
        ('customer again', () => _twin(device)),
        // (The main device draws a step rarely: the owner looks at the
        // list three times as often as anything else.)
        if (hub) ...[
          ('the owner answers', _answerTwins),
          ('the owner answers', _answerTwins),
          ('the owner answers', _answerTwins),
          ('merge undone', _undoMerge),
        ],
      ],
      if (_on(Feature14d.productRelink) && hub)
        ('product deleted / made again', _recreateProduct),
      if (_on(Feature14d.reconcile) && hub)
        ('a new epoch (restore / promote)', _newEpoch),
    ];
    final (name, run) = steps[random.nextInt(steps.length)];
    String? what;
    try {
      what = await run();
      if (what != null) done[name] = (done[name] ?? 0) + 1;
    } on TestFailure {
      rethrow;
    } on DatabaseException catch (error) {
      what = 'refused by the database (${'$error'.split('\n').first})';
    } on Exception catch (error) {
      // A rule of the app: not now, too old, nothing left to return…
      what = 'not done: ${'$error'.split('\n').first}';
    }
    say('${device.name}: 1.4d $name — ${what ?? 'nothing to do'}');
    await books.note(device);
  }

  // ---- Selling -------------------------------------------------------------

  Future<String?> _sell(SimDevice device) async {
    final products = await _rows(
      device,
      "SELECT uuid FROM products WHERE kind = 'GOODS' AND is_active = 1 "
      'ORDER BY id',
    );
    if (products.isEmpty) return null;
    final items = <String, int>{
      for (var i = 1 + random.nextInt(2); i > 0; i--)
        SyncSchema.uuidText(_one(products)!['uuid']): 1 + random.nextInt(3),
    };
    final customers = await _rows(
      device,
      'SELECT uuid FROM customers WHERE is_active = 1 ORDER BY id',
    );
    final customer = customers.isEmpty || random.nextInt(3) > 0
        ? null
        : SyncSchema.uuidText(_one(customers)!['uuid']);
    final sale = await shop.sell(
      device,
      items,
      customer: customer,
      paid: customer == null ? null : 0,
    );
    realSales[sale.uuid] = device;
    return 'sells ${sale.invoiceNo} (${sale.totalMinor})'
        '${customer == null ? '' : ' on credit'}';
  }

  // ---- Corrections anywhere ----------------------------------------------

  Future<String?> _correct(SimDevice device) async {
    // Any sale this device knows — its own or not.
    final known = [
      for (final row in await _rows(
        device,
        'SELECT uuid, invoice_no FROM invoices WHERE voided_at IS NULL '
        'ORDER BY id',
      ))
        if (realSales.containsKey(SyncSchema.uuidText(row['uuid']))) row,
    ];
    final row = _one(known);
    if (row == null) return null;
    final uuid = SyncSchema.uuidText(row['uuid']);
    final number = row['invoice_no'];
    switch (random.nextInt(8)) {
      case 0:
        // The cashier opens the void and walks away: asked for, never
        // used — let go, or (the app is killed) never said.
        final why = await Ops14d.claimInvoice(sim, device, uuid);
        await Ops14d.hangUp(device);
        if (why != null) return 'asks for $number: $why';
        final told = random.nextBool();
        await Ops14d.letGoOfInvoice(sim, device, uuid, told: told);
        return 'asks for $number and lets go'
            '${told ? '' : ' without saying so'}';
      case 1 || 2 || 3:
        final back = await shop.returnOf(device, uuid, {0: 1});
        return 'takes back one of $number (return ${back.returnNo})';
      default:
        await shop.voidSale(device, uuid, reason: 'chaos');
        voided[uuid] = device;
        return 'voids $number';
    }
  }

  // ---- Accounts and renewals ---------------------------------------------

  Future<String?> _account(SimDevice device) async {
    final customers = await _rows(
      device,
      'SELECT uuid FROM customers WHERE is_active = 1 ORDER BY id',
    );
    final customer = _one(customers);
    if (customer == null) return null;
    final number = 'L-${_tag()}';
    await shop.account(
      device,
      SyncSchema.uuidText(customer['uuid']),
      number,
      renewalDays: random.nextInt(4) == 0 ? null : 30,
    );
    return 'account $number';
  }

  Future<String?> _renew(SimDevice device) async {
    final accounts = await _rows(
      device,
      'SELECT a.uuid, a.account_number, c.uuid AS customer '
      'FROM customer_accounts a JOIN customers c ON c.id = a.customer_id '
      "WHERE a.is_active = 1 AND c.is_active = 1 "
      "AND a.account_number LIKE 'L-%' ORDER BY a.id",
    );
    final account = _one(accounts);
    if (account == null) return null;
    final lines = await _rows(
      device,
      "SELECT uuid FROM products WHERE kind = 'SERVICE' "
      'AND sold_from_code_stock = 0 AND is_active = 1 ORDER BY id',
    );
    final line = lines.isEmpty
        ? await shop.product(device, 'Line ${_tag()}',
            price: 35000, service: true)
        : SyncSchema.uuidText(_one(lines)!['uuid']);
    final sale = await shop.sell(
      device,
      {line: 1},
      customer: SyncSchema.uuidText(account['customer']),
      account: SyncSchema.uuidText(account['uuid']),
    );
    realSales[sale.uuid] = device;
    return 'renews ${account['account_number']} with ${sale.invoiceNo}';
  }

  // ---- The same customer twice -------------------------------------------

  static const List<String> _names = ['Abu Twin', 'abu  twin', 'ABU TWIN', 'Um Twin'];
  static const List<String?> _phones = [null, null, '0944 000 111', '0944000111', '0955 222 333'];

  Future<String?> _twin(SimDevice device) async {
    final name = _names[random.nextInt(_names.length)];
    final phone = _phones[random.nextInt(_phones.length)];
    await shop.customer(device, name, phone: phone);
    return '"$name" ${phone ?? '(no phone)'}';
  }

  Future<int> _owedOnMainDevice() => SimShop._int(
        sim.hub.db,
        'SELECT COALESCE(SUM(direction * amount_base_minor), 0) '
        'FROM debt_transactions',
      );

  Future<String?> _answerTwins() async {
    final hub = sim.hub.db;
    final items = [
      for (final item in await ReviewList(hub).items())
        if (item.action == AuditAction.syncCustomerTwin.db) item,
    ];
    final item = _one(items);
    if (item == null) return null;
    final merge = random.nextInt(3) > 0;
    final owed = await _owedOnMainDevice();
    await Ops14d.answerTwin(hub, item, merge: merge);
    expect(await _owedOnMainDevice(), owed,
        reason: 'answering "the same customer?" neither makes nor loses '
            'money');
    return merge
        ? 'merges ${item.details['row']} into ${item.details['other']}'
        : 'says they are two people';
  }

  Future<String?> _undoMerge() async {
    final hub = sim.hub.db;
    final merged = _one(await Ops14d.undoableMerges(hub));
    if (merged == null) return null;
    final id = await SimShop.idOf(sim.hub, 'customers', merged);
    if (id == null) return null;
    final owed = await _owedOnMainDevice();
    await Ops14d.undoCustomerMerge(hub, id);
    expect(await _owedOnMainDevice(), owed,
        reason: 'undoing a merge neither makes nor loses money');
    return 'undoes the merge of $merged';
  }

  // ---- A product deleted and made again ----------------------------------

  Future<String?> _recreateProduct() async {
    final hub = sim.hub;
    if (_goneBarcodes.isNotEmpty && random.nextBool()) {
      final barcode = _goneBarcodes.removeLast();
      await shop.product(hub, 'Again ${_tag()}', barcode: barcode);
      return 'makes the product with barcode $barcode again';
    }
    final product = _one(await _rows(
      hub,
      "SELECT id, barcode FROM products WHERE barcode IS NOT NULL "
      "AND kind = 'GOODS' ORDER BY id",
    ));
    if (product == null) return null;
    final result =
        await ProductRepository(hub.db).delete(product['id']! as int);
    if (result != ProductDeleteResult.deleted) return 'a product switched off';
    _goneBarcodes.add(product['barcode']! as String);
    return 'deletes the product with barcode ${product['barcode']}';
  }

  // ---- A new epoch -------------------------------------------------------

  /// THE MAIN DEVICE IS AT A NEW EPOCH (as after a restore or a promote —
  /// the blunt way, `Sim.raiseEpoch`): every device's position means
  /// nothing any more, and each one reconciles at its next connection,
  /// with whatever it holds unsent. The laws at the next rest are the
  /// proof that nothing was lost.
  Future<String?> _newEpoch() async {
    final epoch = await sim.raiseEpoch();
    return 'the main device is at epoch $epoch: everybody reconciles';
  }

  // ---- The laws ----------------------------------------------------------

  /// WHAT MUST HOLD ONCE EVERYBODY HAS SENT AND TAKEN EVERYTHING — "money
  /// must never vanish":
  ///  1. every document any device ever committed is on the main device,
  ///     once, with its money (`ShopBooks.expectOnMainDevice`) — also the
  ///     work of a device that was removed and came back;
  ///  2. what all customers owe is what the ledger entries ever made say:
  ///     a merge moves a balance, it makes and loses nothing (same call);
  ///  3. a merged-away customer owes nothing and nothing points at it;
  ///  4. the renewals of every account form one chain that ends at the
  ///     account's dates;
  ///  5. no ledger entry is taken back twice (two voids of one sale that
  ///     met), and a void a device made is a void on the main device;
  ///  6. nobody is left holding an invoice.
  ///
  /// [devices]: the devices of the shop that are at rest with the main
  /// device. [away]: removed, not back — their unsent work is excused.
  /// [apart]: the old main device while it is away (`hubChange`) — what
  /// only it holds is excused until it is back.
  Future<void> expectAtRest(
    List<SimDevice> devices, {
    Set<SimDevice> away = const {},
    Set<String> deletedInvoices = const {},
    Set<String> deletedExpenses = const {},
    Set<String> deletedReturns = const {},
    SimDevice? apart,
    String when = '',
  }) async {
    final hub = sim.hub.db;
    await books.expectOnMainDevice(
      sim,
      away: away,
      deletedInvoices: deletedInvoices,
      deletedExpenses: deletedExpenses,
      deletedReturns: deletedReturns,
      apart: apart,
      when: when,
    );
    await ShopBooks.expectMergedAreEmpty(sim, devices, when: when);
    if (_on(Feature14d.doubleRenewal) || !_on(Feature14d.accounts)) {
      await ShopBooks.expectRenewalChains(hub, when: when);
    }
    expect(
      await hub.rawQuery(
        'SELECT d.id, COUNT(*) AS n FROM debt_transactions d '
        'JOIN debt_transactions r ON r.reverses_id = d.id '
        'GROUP BY d.id HAVING COUNT(*) > 1',
      ),
      isEmpty,
      reason: '$when — no ledger entry is taken back twice',
    );
    for (final MapEntry(key: uuid, value: by) in voided.entries) {
      if (away.contains(by) || deletedInvoices.contains(uuid)) continue;
      // (A void only the old main device took comes when it is back.)
      if (apart != null &&
          (await SimShop.row(apart, 'invoices', uuid))?['voided_at'] != null) {
        continue;
      }
      final row = await SimShop.row(sim.hub, 'invoices', uuid);
      if (row == null) continue;
      // (Voided on the old main device and then DELETED there while it was
      // apart: the void went with its row. The shop keeps the sale, and the
      // owner has it on the review list — seed 32357.)
      if (row['voided_at'] == null &&
          (await hub.query(
            'audit_log',
            where: 'action = ? AND details LIKE ?',
            whereArgs: [AuditAction.syncDeleteKept.db, '%"row":"$uuid"%'],
          ))
              .isNotEmpty) {
        continue;
      }
      expect(row['voided_at'], isNotNull,
          reason: '$when — the void ${by.name} made of sale '
              '${row['invoice_no']} is on the main device');
    }
    if (away.isEmpty) {
      expect(
        await SyncStore(hub).readPrefix(CorrectionClaims.prefix),
        isEmpty,
        reason: '$when — nobody is left holding a paper',
      );
    }
  }
}

/// THE MAIN DEVICE CHANGES (`Feature14d.hubChange`; app 1.4.3,
/// `hub_change.dart`): what the chaos run needs to promote, move and tell —
/// the same calls `sync_hubchange_test.dart` makes.
abstract final class HubMoves {
  /// What a main device ([device]) answers as a host (its own card key).
  static HubHost hostOf(Sim sim, SimDevice device) => HubHost(
        appVersion: Sim.appVersion,
        factory: databaseFactoryFfi,
        workDir: () async =>
            Directory(p.join(sim.root.path, device.name, 'work')),
        maxDevices: () async => sim.maxDevices,
        shopName: () async => 'Sim shop',
        approve: (request) async => sim.approve,
        codeCipher: device.cipher,
      );

  /// The code [hub] shows under "Add a device", as a counter scans it.
  static Future<PairingOffer> codeOf(SimDevice hub) async {
    final shop = (await hub.identity()).shopId!;
    return PairingOffer(
      addresses: const ['192.168.1.7'],
      port: 48621,
      secret: PairingOffer.newSecret(),
      hubKeyFingerprint: syncKeyFingerprint(hub.publicKey),
      shopIdPrefix: shop.sublist(0, PairingOffer.shopPrefixLength),
    );
  }

  /// [from] (the main device now) reaches [old] (the main device it
  /// replaced) and greets it as `HubRuntime` does. True when [old] learned
  /// that it was replaced.
  static Future<bool> tell(Sim sim, SimDevice from, SimDevice old) async {
    final (mine, theirs) = MemoryLink.pair();
    final serving = HubSession(
      db: old.db,
      link: theirs,
      host: hostOf(sim, old),
      peerDeviceNo: (await from.identity()).deviceNo,
      peerAddress: '192.168.1.9',
    ).run();
    final told = await HubChange.tellFormerHub(
      mine,
      from.db,
      appVersion: Sim.appVersion,
      port: 48700,
    );
    mine.cut();
    await serving;
    return told;
  }

  /// [follower] follows [hub] OVER ITS ADD-DEVICE CODE (`HubChange
  /// .followOver`): the way for a counter that does not know [hub] (or
  /// that [hub] does not know) — it is admitted again under its own
  /// number. The name of the main device it follows now.
  static Future<String> followOverCode(
    Sim sim,
    SimDevice follower,
    SimDevice hub,
  ) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    hubEnd.onSend =
        (message) => sim.onHubSends?.call(follower.name, message);
    final serving = HubSession(
      db: hub.db,
      link: hubEnd,
      host: hostOf(sim, hub),
    ).run();
    final session = JoinSession(clientEnd);
    try {
      final name = await HubChange.followOver(
        follower.db,
        await codeOf(hub),
        publicKey: follower.publicKey,
        appVersion: Sim.appVersion,
        ask: session.request,
      );
      await session.done();
      return name;
    } finally {
      clientEnd.cut();
      await serving;
    }
  }

  /// [follower] scans [hub]'s code as the app does: OVER THE ADD-DEVICE
  /// CODE (`ClientRuntime.follow` → `HubChange.followOver`). Only when the
  /// two already know each other (each has the other's key in its list of
  /// devices), now and then the plain `HubChange.follow` instead — a
  /// variant kept covered. (Seeds 1150, 1183 of `SOUQI_14D=all`: plain
  /// `follow` while the new main device did not know the counter left the
  /// counter refused `unknownDevice` at its next connection — not the
  /// app's way, coordinator 9 Dec.)
  static Future<void> follow(
    Sim sim,
    SimDevice follower,
    SimDevice hub,
    Random random,
    void Function(String line) say,
  ) async {
    if (random.nextInt(4) == 0 &&
        await knows(hub, follower) &&
        await knows(follower, hub)) {
      expect(await HubChange.follow(follower.db, await codeOf(hub)),
          (await hub.identity()).deviceNo,
          reason: '${follower.name} follows ${hub.name}');
      say('   ${follower.name} knows ${hub.name}, and it knows it: it scans '
          'its code and follows it (no link)');
      return;
    }
    say('   ${follower.name} follows over the Add-device code');
    expect(await followOverCode(sim, follower, hub),
        (await hub.identity()).deviceName,
        reason: '${follower.name} follows ${hub.name}');
  }

  /// Whether [whom]'s key is in [who]'s list of devices (not revoked).
  static Future<bool> knows(SimDevice who, SimDevice whom) async {
    final rows = await who.db.query(
      'devices',
      columns: ['public_key'],
      where: 'device_no = ? AND revoked_at IS NULL',
      whereArgs: [(await whom.identity()).deviceNo],
    );
    return rows.isNotEmpty && rows.first['public_key'] != null;
  }

  /// Whether [device] is the main device in its own eyes.
  static Future<bool> isMain(SimDevice device) async =>
      (await device.identity()).role == DeviceRole.hub;
}

/// ONE CONNECTION THAT STAYS OPEN (as the app's does) between the
/// simulator's main device and [client]: caught up, it waits for the main
/// device's word — the way a MOVE reaches its target.
class SimLive {
  SimLive._(this.clientEnd, this.hubEnd, this.session);

  final MemoryLink clientEnd;
  final MemoryLink hubEnd;
  final HubSession session;
  final Completer<void> _caughtUp = Completer<void>();
  late final Future<void> done;
  SyncRefusedException? refused;
  bool promoted = false;

  Future<void> get caughtUp => _caughtUp.future;

  static Future<SimLive> open(Sim sim, SimDevice client) async {
    final (clientEnd, hubEnd) = MemoryLink.pair();
    final session = HubSession(
      db: sim.hub.db,
      link: hubEnd,
      host: sim.host,
      peerDeviceNo: (await client.identity()).deviceNo,
      peerAddress: '192.168.1.3',
    );
    final live = SimLive._(clientEnd, hubEnd, session);
    final serving = session.run();
    final running = ClientSession(
      db: client.db,
      link: clientEnd,
      appVersion: Sim.appVersion,
      batchLimit: client.batchLimit,
      pushLimit: client.pushLimit,
      codeCipher: client.cipher,
      outboxPoll: const Duration(milliseconds: 20),
      events: ClientEvents(
        onCaughtUp: (_) {
          if (!live._caughtUp.isCompleted) live._caughtUp.complete();
        },
        onPromoted: () => live.promoted = true,
      ),
    ).run().then<void>(
      (_) {},
      onError: (Object error) {
        if (error is SyncRefusedException) live.refused = error;
      },
    );
    live.done = Future.wait([running, serving]).then((_) {
      if (!live._caughtUp.isCompleted) live._caughtUp.complete();
    });
    return live;
  }

  /// The main device's log has grown: it says so.
  Future<void> news(SimDevice hub) async =>
      session.notify(await SyncRepository(hub.db).head());

  /// The link is cut once [hubSide] (or the client) has sent [count] more
  /// messages.
  void cutAfter(bool hubSide, int count) {
    final end = hubSide ? hubEnd : clientEnd;
    final from = end.sent;
    end.onSend = (message) {
      if (end.sent - from >= count) end.cut();
    };
  }

  /// Ends it (from the client's side) and waits for both.
  Future<void> close() async {
    clientEnd.cut();
    await done;
  }
}
