import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/format/document_number.dart';
import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/sync_repository.dart';
import 'field_copy.dart';
import 'review_list.dart';
import 'sync_outbox.dart';
import 'sync_protocol.dart';
import 'sync_spec.dart' show WireRow;
import 'sync_store.dart';

/// A REMOVED DEVICE HANDS IN (app 1.4.3).
///
/// A device the owner removed — or one that was lost and is found again —
/// may hold work the main device never received: sales, returns, voids,
/// payments, ledger entries, expenses, shifts, audit lines, card sales.
/// MONEY MUST NEVER VANISH FROM THE SHOP'S BOOKS, so removal is not the end
/// of the conversation:
///
/// 1. THE MAIN DEVICE KEEPS WHAT THE HAND-IN NEEDS ([HandInDesk.removed]):
///    how much of the device's log it has (`gone:<N>`) and the rows of it
///    that wait.
/// 2. THE DEVICE CONNECTS AGAIN. It is not refused: the greeting is answered
///    with `handin` ([HandInDesk.greet]). From that moment the device's own
///    database refuses every write to a shop table ([RemovedDevice.freeze])
///    — nothing new can enter its log — and it sends its whole log exactly
///    as always. The main device writes each batch in one transaction, by
///    position (`SyncReceiver.receive(handIn: true)`): a batch that arrives
///    twice writes nothing, a cut anywhere is continued from where the main
///    device is.
/// 3. EVERY HANDED-IN DOCUMENT IS SHOWN TO THE OWNER ([HandIn]): one line
///    of the audit log per document, on the review list.
/// 4. THE DEVICE ASKS TO BE RETIRED when its log is empty
///    ([HandIn.retire]): the main device settles what still waits, forgets
///    what it kept for the device and writes down that it is retired
///    (`retired:<N>`). From then on the device is refused, for good.
///
/// WHAT A REMOVED DEVICE MAY NOT DO ANY MORE: change the catalog. A change
/// it made to a product, a price, a customer the shop already has is NOT
/// applied — it is recorded as a conflict whose lost values are the
/// device's, and the owner puts them in with one tap if they are wanted. A
/// product or a customer it MADE is taken (its sales point at it).
///
/// NOTHING IS DROPPED SILENTLY: a device that is refused as retired while it
/// still holds unsent lines keeps them and says so
/// ([RemovedPhase.stranded]).
class HandInDesk {
  HandInDesk._();

  /// MAIN DEVICE (`sync_state`): how much of removed device N's log the
  /// main device has — its position at the removal, moved by the hand-in.
  static const String gonePrefix = 'gone:';

  /// MAIN DEVICE (`sync_state`): when device N was retired (epoch ms).
  static const String retiredPrefix = 'retired:';

  /// MAIN DEVICE (`sync_state`): how much of THE MAIN DEVICE'S log removed
  /// device N had pulled when it was removed — while it has not handed in,
  /// the log is not tidied past it ([holding]).
  static const String heldPrefix = 'held:';

  static String goneKey(int deviceNo) => '$gonePrefix$deviceNo';

  static String retiredKey(int deviceNo) => '$retiredPrefix$deviceNo';

  static String heldKey(int deviceNo) => '$heldPrefix$deviceNo';

  /// MAIN DEVICE (`SyncStore.deviceKey`): how many documents and rows the
  /// device has handed in so far, and the last line of the audit log when
  /// it was removed (a document is on the list once PER HAND-IN).
  static const String documentsName = ':handin_docs';
  static const String rowsName = ':handin_rows';
  static const String sinceName = ':handin_from';

  /// MAIN DEVICE (`SyncStore.deviceKey`): its epoch when it removed the
  /// device — the same epoch at the hand-in means the same log, the same
  /// rows: what the device says the main device had, it had
  /// ([HandIn.sameLog]).
  static const String epochName = ':handin_epoch';

  /// MAIN DEVICE (`sync_state`, app 1.4.4): device N WAS THE MAIN DEVICE
  /// and this device (or the one it moved from) replaced it by a promote —
  /// it hands in, once, like a removed device, and is retired. JSON:
  /// `by` (the device that was promoted), `cur` (how much of N's log that
  /// device had: the hand-in starts there), `epoch` (the epoch of N's log
  /// `cur` is a position in), `knew` (the epoch it knew N at — the word "I
  /// replaced you" says it), `address` (where N was reached). Kept after
  /// the retirement (the Devices page says "replaced as the main device");
  /// goes with the main device on a move.
  static const String formerMainPrefix = 'wasmain:';

  static String formerMainKey(int deviceNo) => '$formerMainPrefix$deviceNo';

  /// THE OLD MAIN DEVICE [deviceNo] WAS REPLACED BY A PROMOTE OF [by] (this
  /// device; inside the promote's transaction, after the epoch went up and
  /// the old main device's row was revoked): its hand-in is opened exactly
  /// as for a removed device ([removed]) — from [position] of its log (what
  /// [by] had pulled of it, in a log of epoch [logEpoch]) — and THIS
  /// device's log is held from its head on, so that what it deletes from
  /// now on is still here when the old main device hands in.
  static Future<void> replaced(
    Transaction txn,
    int deviceNo, {
    required int by,
    required int position,
    required int logEpoch,
    required int knew,
    String? address,
  }) async {
    final store = SyncStore(txn);
    await store.write(goneKey(deviceNo), position);
    await store.write(heldKey(deviceNo), await SyncRepository(txn).head());
    await store.write(retiredKey(deviceNo), null);
    await store.write(SyncStore.deviceKey(deviceNo, documentsName), null);
    await store.write(SyncStore.deviceKey(deviceNo, rowsName), null);
    final last = await txn.rawQuery('SELECT MAX(id) AS id FROM audit_log');
    await store.write(
      SyncStore.deviceKey(deviceNo, sinceName),
      (last.first['id'] as int?) ?? 0,
    );
    await store.write(
      SyncStore.deviceKey(deviceNo, epochName),
      await _epoch(txn),
    );
    await store.write(
      formerMainKey(deviceNo),
      jsonEncode({
        'by': by,
        'cur': position,
        'epoch': logEpoch,
        'knew': knew,
        'address': ?address,
      }),
    );
  }

  /// What this main device keeps of [deviceNo] as a replaced old main
  /// device ([formerMainKey]); null when it is not one.
  static Future<FormerMain?> formerMain(
    DatabaseExecutor db,
    int deviceNo,
  ) async {
    final text = await SyncStore(db).readString(formerMainKey(deviceNo));
    return text == null ? null : FormerMain.parse(deviceNo, text);
  }

  /// Every replaced old main device whose hand-in is still open (not
  /// retired, not added again).
  static Future<List<FormerMain>> formerMainsWaiting(
    DatabaseExecutor db,
  ) async {
    final store = SyncStore(db);
    final out = <FormerMain>[];
    for (final MapEntry(:key, :value)
        in (await store.readPrefix(formerMainPrefix)).entries) {
      final no = int.tryParse(key.substring(formerMainPrefix.length));
      if (no == null || value is! String) continue;
      if (await position(db, no) == null) continue;
      final former = FormerMain.parse(no, value);
      if (former != null) out.add(former);
    }
    return out;
  }

  /// DEVICE [deviceNo] IS BEING REMOVED (inside the removal's transaction,
  /// BEFORE its row in `sync_peers` goes): its position is kept.
  static Future<void> removed(Transaction txn, int deviceNo) async {
    final peer = await txn.query(
      'sync_peers',
      columns: ['pushed_seq', 'pulled_seq'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    // No device of the shop (removed already): what is kept stays.
    if (peer.isEmpty) return;
    final store = SyncStore(txn);
    await store.write(
      goneKey(deviceNo),
      (peer.first['pushed_seq'] as int?) ?? 0,
    );
    await store.write(
      heldKey(deviceNo),
      (peer.first['pulled_seq'] as int?) ?? 0,
    );
    await store.write(retiredKey(deviceNo), null);
    await store.write(SyncStore.deviceKey(deviceNo, documentsName), null);
    await store.write(SyncStore.deviceKey(deviceNo, rowsName), null);
    final last = await txn.rawQuery('SELECT MAX(id) AS id FROM audit_log');
    await store.write(
      SyncStore.deviceKey(deviceNo, sinceName),
      (last.first['id'] as int?) ?? 0,
    );
    await store.write(
      SyncStore.deviceKey(deviceNo, epochName),
      await _epoch(txn),
    );
  }

  static Future<int> _epoch(DatabaseExecutor db) async {
    final rows = await db.query(
      'local_state',
      columns: ['epoch'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isEmpty ? 0 : (rows.first['epoch'] as int?) ?? 0;
  }

  /// THE SAME PHONE IS ADDED AGAIN (inside the adding's transaction): it
  /// starts from a new copy of the shop, so nothing is kept for its earlier
  /// self. When it had NOT handed in, the audit log says so — what it had
  /// not sent stayed on that phone.
  static Future<void> admitted(Transaction txn, int deviceNo) async {
    final store = SyncStore(txn);
    final unfinished = await store.read(goneKey(deviceNo)) != null &&
        await store.read(retiredKey(deviceNo)) == null;
    if (unfinished) {
      final waiting =
          await store.countPrefix(SyncStore.waitKeyPrefix(deviceNo));
      await AuditRepository(txn).log(
        AuditAction.deviceHandIn,
        entityType: 'device',
        details: {
          'device_no': deviceNo,
          'name': await _name(txn, deviceNo),
          'documents':
              await store.readInt(SyncStore.deviceKey(deviceNo, documentsName)),
          'rows': await store.readInt(SyncStore.deviceKey(deviceNo, rowsName)),
          'dropped': waiting == 0 ? null : waiting,
          'unfinished': 1,
        },
      );
    }
    await _forget(store, deviceNo);
    await store.write(retiredKey(deviceNo), null);
    await store.write(formerMainKey(deviceNo), null);
  }

  static Future<void> _forget(SyncStore store, int deviceNo) async {
    await store.write(goneKey(deviceNo), null);
    await store.write(heldKey(deviceNo), null);
    await store.deletePrefix(SyncStore.waitKeyPrefix(deviceNo));
    await store.deletePrefix('${SyncStore.devicePrefix}$deviceNo:');
  }

  static Future<String?> _name(DatabaseExecutor db, int deviceNo) async {
    final rows = await db.query(
      'devices',
      columns: ['name'],
      where: 'device_no = ?',
      whereArgs: [deviceNo],
      limit: 1,
    );
    final name = rows.isEmpty ? null : rows.first['name'] as String?;
    return name == null || name.isEmpty ? null : name;
  }

  /// How much of removed device [deviceNo]'s log the main device has, while
  /// its hand-in is open; null when there is none (never removed, retired,
  /// added again).
  static Future<int?> position(DatabaseExecutor db, int deviceNo) async {
    final store = SyncStore(db);
    if (await store.read(retiredKey(deviceNo)) != null) return null;
    final value = await store.read(goneKey(deviceNo));
    return value is int ? value : null;
  }

  /// A RETIRED device: the line of its log the main device had everything
  /// up to when it retired it (null for a device retired without one). It
  /// goes with every refusal, so that the device can tell "the main device
  /// has all I made" from "records are still only here" — and say which.
  static Future<int?> retiredPosition(
    DatabaseExecutor db,
    int deviceNo,
  ) async {
    final store = SyncStore(db);
    if (await store.read(retiredKey(deviceNo)) == null) return null;
    final value = await store.read(goneKey(deviceNo));
    return value is int ? value : null;
  }

  /// The refusal of a retired device: `retired` 1 and, when known, `pushed`
  /// ([retiredPosition]).
  static Future<SyncRefusedException> refusal(
    DatabaseExecutor db,
    int deviceNo,
  ) async {
    final at = await retiredPosition(db, deviceNo);
    return SyncRefusedException(SyncRefusal.revoked, {
      'retired': 1,
      'pushed': ?at,
    });
  }

  static Future<bool> isRetired(DatabaseExecutor db, int deviceNo) async =>
      await SyncStore(db).read(retiredKey(deviceNo)) != null;

  /// MAIN DEVICE: the line of its log below which it may not tidy, for the
  /// removed devices that have not handed in yet (the lowest of what they
  /// had pulled) — null when none holds it.
  ///
  /// WHY: a delete the device never heard of must still be HERE when the
  /// device hands in — its line and its tombstone — or the device's change
  /// to the deleted row would bring the row back (a deleted sale back on
  /// the books; chaos seed 101). A removed device is a reader of the log
  /// like any other until it is retired or added again.
  ///
  /// NOT FOR EVER: a hold below the floor holds nothing any more — the log
  /// was cut past it for its age or size (`SyncRepository.hubKeepFor`,
  /// `hubMaxLines`, the limits every device that is away is under) — and is
  /// left out. A device that never comes back costs at most that. When it
  /// does come back after all, its hand-in is blind to deletes, and the
  /// receiver keeps a row it changed but the main device no longer has from
  /// coming back all the same (`HandIn.deletedHere`).
  static Future<int?> holding(DatabaseExecutor db) async {
    final held = await SyncStore(db).readPrefix(heldPrefix);
    if (held.isEmpty) return null;
    final floor = await SyncRepository(db).floor();
    int? lowest;
    for (final value in held.values) {
      if (value is! int || value < floor) continue;
      if (lowest == null || value < lowest) lowest = value;
    }
    return lowest;
  }

  /// A REMOVED DEVICE GREETS. Null: it is retired — refused, for good.
  /// Otherwise it hands in, and the answer is the line of ITS log the main
  /// device has everything up to.
  ///
  /// A device that was removed by app 1.4.2 has no position here (that
  /// version forgot it): the hand-in starts from where the device says the
  /// main device is. A row is its uuid — what arrives a second time changes
  /// nothing.
  ///
  /// A REPLACED OLD MAIN DEVICE (app 1.4.4, [formerMainKey]) that greets
  /// with an epoch other than the one of the log its position was taken in
  /// (it was put back from a backup while it was away): that position
  /// means nothing in the log it holds now. Before anything of it has
  /// arrived, the hand-in starts where the device says ([deviceEpoch]).
  static Future<int?> greet(
    Database db,
    int deviceNo,
    Object? devicePushed, {
    Object? deviceEpoch,
  }) =>
      db.transaction((txn) async {
        final store = SyncStore(txn);
        if (await store.read(retiredKey(deviceNo)) != null) return null;
        final kept = await store.read(goneKey(deviceNo));
        final former = await formerMain(txn, deviceNo);
        if (former != null &&
            kept is int &&
            kept == former.cur &&
            deviceEpoch is int &&
            deviceEpoch != former.epoch) {
          final from =
              devicePushed is int && devicePushed > 0 ? devicePushed : 0;
          await store.write(goneKey(deviceNo), from);
          await store.write(
            formerMainKey(deviceNo),
            jsonEncode({...former.toJson(), 'cur': from, 'epoch': deviceEpoch}),
          );
          return from;
        }
        if (kept is int) return kept;
        final from = devicePushed is int && devicePushed > 0 ? devicePushed : 0;
        await store.write(goneKey(deviceNo), from);
        return from;
      });

  /// THE REMOVED DEVICES, for the main device's list: each one's state.
  static Future<Map<int, HandInState>> states(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final gone = await store.readPrefix(gonePrefix);
    final retired = await store.readPrefix(retiredPrefix);
    final formerMains = <int, int>{
      for (final MapEntry(:key, :value)
          in (await store.readPrefix(formerMainPrefix)).entries)
        if (int.tryParse(key.substring(formerMainPrefix.length))
            case final int no)
          if (value is String) no: FormerMain.parse(no, value)?.by ?? 0,
    };
    final out = <int, HandInState>{};
    for (final MapEntry(:key, :value) in retired.entries) {
      final device = int.tryParse(key.substring(retiredPrefix.length));
      if (device == null) continue;
      out[device] = HandInState(
        retiredAt: value is int && value > 1
            ? DateTime.fromMillisecondsSinceEpoch(value, isUtc: true)
            : null,
        retired: true,
        replacedBy: formerMains[device],
      );
    }
    for (final key in gone.keys) {
      final device = int.tryParse(key.substring(gonePrefix.length));
      if (device == null || out.containsKey(device)) continue;
      out[device] = HandInState(
        retired: false,
        documents:
            await store.readInt(SyncStore.deviceKey(device, documentsName)),
        replacedBy: formerMains[device],
      );
    }
    return out;
  }
}

/// A REPLACED OLD MAIN DEVICE as the main device keeps it
/// ([HandInDesk.formerMainKey], app 1.4.4).
class FormerMain {
  const FormerMain({
    required this.deviceNo,
    required this.by,
    required this.cur,
    required this.epoch,
    this.knew,
    this.address,
  });

  static FormerMain? parse(int deviceNo, String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final by = json['by'];
    final cur = json['cur'];
    final epoch = json['epoch'];
    if (by is! int || cur is! int || epoch is! int) return null;
    final knew = json['knew'];
    final address = json['address'];
    return FormerMain(
      deviceNo: deviceNo,
      by: by,
      cur: cur,
      epoch: epoch,
      knew: knew is int ? knew : null,
      address: address is String ? address : null,
    );
  }

  /// The old main device.
  final int deviceNo;

  /// The device that was promoted in its place.
  final int by;

  /// How much of its log [by] had — in a log of [epoch].
  final int cur;
  final int epoch;

  /// The epoch [by] knew it at ("I replaced you, that I knew at …").
  final int? knew;

  /// Where it was reached.
  final String? address;

  Map<String, Object?> toJson() => {
        'by': by,
        'cur': cur,
        'epoch': epoch,
        'knew': ?knew,
        'address': ?address,
      };
}

/// What the main device knows of a removed device's hand-in.
class HandInState {
  const HandInState({
    required this.retired,
    this.retiredAt,
    this.documents = 0,
    this.replacedBy,
  });

  /// It was the MAIN DEVICE, replaced by a promote of this device (its
  /// number; app 1.4.4) — not a removed counter.
  final int? replacedBy;

  /// It handed in everything and is refused for good.
  final bool retired;
  final DateTime? retiredAt;

  /// Documents handed in so far (while it is not retired).
  final int documents;
}

/// ONE BATCH OF A HAND-IN on the main device — what `SyncReceiver` asks
/// while it writes the rows of a removed device, and what it tells: every
/// DOCUMENT the batch brought gets one line of the audit log
/// ([AuditAction.syncHandedIn]) and is put on the owner's review list.
///
/// A DOCUMENT, NOT A ROW: an invoice with five lines, its ledger entry and
/// the cards sold on it is one; so is a return, a shift with its cash, a
/// payment, an entry written by hand, an expense. A void of an invoice the
/// main device already had is one ("void"). Parts that arrive for a paper
/// that already has its line add none.
class HandIn {
  HandIn._(
    this._txn,
    this.device,
    this.position,
    this._name,
    this._since, {
    required this.sameLog,
    this.formerMain,
  });

  final Transaction _txn;

  /// The removed device.
  final int device;

  /// How much of its log the main device has.
  final int position;

  /// The main device's log and rows are the ones it removed the device
  /// from: no restore, no new main device since. Only then is "the device
  /// changed a row the main device had" proof that a row that is not here
  /// was deleted here ([deletedHere]); otherwise it is taken, as any row.
  final bool sameLog;
  final String? _name;

  /// Lines of the audit log up to here are from before this hand-in.
  final int _since;

  /// The device WAS THE MAIN DEVICE (app 1.4.4, `HandInDesk.formerMainKey`):
  /// rows of the tables only a main device writes come too — a new one is
  /// taken (its sales point at it: a user, a category, cards it loaded), a
  /// change of one the shop has is not applied (a conflict the owner can
  /// put back, as for the catalog), a delete is not carried out.
  final FormerMain? formerMain;

  /// Tables of a main device whose rows a replaced old main device's hand-in
  /// leaves alone altogether: the list of devices is the new main device's
  /// (a device the old one added or removed while away is added or removed
  /// here again), and so is what was archived.
  static const Set<String> formerMainSkips = {
    'devices',
    'archive_runs',
    'archived_days',
    'archived_stock',
    'archived_costs',
  };

  /// A CHANGE to a row of these the shop already has is not applied, and a
  /// delete is not carried out: the catalog is the shop's.
  static const Set<String> catalog = {
    'products',
    'product_packages',
    'product_level_prices',
    'package_level_prices',
    'customers',
    'customer_accounts',
  };

  /// The hand-in of [deviceNo], inside the batch's transaction. Throws
  /// [SyncRefusedException] (`revoked`) when there is none: the device is
  /// retired (`retired` 1 in the details) or nothing is kept for it.
  static Future<HandIn> open(Transaction txn, int deviceNo) async {
    final rows = await txn.query(
      'devices',
      columns: ['name', 'revoked_at'],
      where: 'device_no = ? AND is_hub = 0',
      whereArgs: [deviceNo],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const SyncRefusedException(SyncRefusal.unknownDevice);
    }
    // Added again while this connection stood: it is no hand-in any more.
    if (rows.first['revoked_at'] == null) {
      throw const SyncRefusedException(SyncRefusal.protocol);
    }
    final store = SyncStore(txn);
    if (await store.read(HandInDesk.retiredKey(deviceNo)) != null) {
      throw await HandInDesk.refusal(txn, deviceNo);
    }
    final at = await store.read(HandInDesk.goneKey(deviceNo));
    if (at is! int) throw const SyncRefusedException(SyncRefusal.revoked);
    final name = rows.first['name'] as String?;
    final epoch = await store.read(
      SyncStore.deviceKey(deviceNo, HandInDesk.epochName),
    );
    return HandIn._(
      txn,
      deviceNo,
      at,
      name == null || name.isEmpty ? null : name,
      await store.readInt(
        SyncStore.deviceKey(deviceNo, HandInDesk.sinceName),
      ),
      sameLog: epoch is int && epoch == await HandInDesk._epoch(txn),
      formerMain: await HandInDesk.formerMain(txn, deviceNo),
    );
  }

  /// The main device has everything up to line [to] of the device's log.
  Future<void> moveTo(int to) =>
      SyncStore(_txn).write(HandInDesk.goneKey(device), to);

  // ---- What the batch brought ----------------------------------------------

  final Map<String, _Paper> _papers = {};

  _Paper _paper(String table, Object id) =>
      _papers['$table:$id'] ??= _Paper(table, id);

  void _part(String table, Object? id) {
    if (id is int) _paper(table, id).parts++;
  }

  Future<_Paper?> _own(String table, Uint8List uuid) async {
    final rows = await _txn.rawQuery(
      'SELECT id FROM "$table" WHERE uuid = ? LIMIT 1',
      [uuid],
    );
    final id = rows.isEmpty ? null : rows.first['id'];
    return id is int ? _paper(table, id) : null;
  }

  /// A row of the device's was written as a new row ([incoming]: its
  /// values, links already as this database's ids).
  Future<void> inserted(
    String table,
    Uint8List uuid,
    Map<String, Object?> incoming,
  ) async {
    switch (table) {
      case 'invoices':
        (await _own(table, uuid))?.kind = 'sale';
      case 'invoice_returns':
        (await _own(table, uuid))?.kind = 'return';
      case 'shifts':
        (await _own(table, uuid))?.kind = 'shift';
      case 'expenses':
        (await _own(table, uuid))?.kind = 'expense';
      case 'invoice_items':
        _part('invoices', incoming['invoice_id']);
      case 'invoice_return_items':
        _part('invoice_returns', incoming['return_id']);
      case 'shift_cash' || 'cash_movements':
        _part('shifts', incoming['shift_id']);
      case 'debt_transactions':
        await _entry(uuid, incoming);
      case 'stock_movements':
        // What a paper moved is part of it; a count, a write-off is a
        // document of its own.
        if (incoming['invoice_id'] is int) {
          _part('invoices', incoming['invoice_id']);
        } else if (incoming['return_id'] is int) {
          _part('invoice_returns', incoming['return_id']);
        } else if (incoming['purchase_item_id'] is int) {
          await _partOf('purchase_items', 'purchase_id', 'purchases',
              incoming['purchase_item_id']);
        } else if (incoming['purchase_return_item_id'] is int) {
          await _partOf('purchase_return_items', 'purchase_return_id',
              'purchase_returns', incoming['purchase_return_item_id']);
        } else if (incoming['transfer_item_id'] is int) {
          await _partOf('stock_transfer_items', 'transfer_id',
              'stock_transfers', incoming['transfer_item_id']);
        } else if (incoming['receipt_item_id'] is int) {
          await _partOf('transfer_receipt_items', 'receipt_id',
              'transfer_receipts', incoming['receipt_item_id']);
        } else if (incoming['stocktake_id'] is int) {
          _part('stocktakes', incoming['stocktake_id']);
        } else {
          (await _own(table, uuid))?.kind = 'stock';
        }
      // Purchases (app 2.0.1), like sales.
      case 'purchases':
        (await _own(table, uuid))?.kind = 'purchase';
      case 'purchase_returns':
        (await _own(table, uuid))?.kind = 'purchase_return';
      case 'purchase_items':
        _part('purchases', incoming['purchase_id']);
      case 'purchase_return_items':
        _part('purchase_returns', incoming['purchase_return_id']);
      // What it ordered (app 2.0.6).
      case 'purchase_orders':
        (await _own(table, uuid))?.kind = 'order';
      case 'purchase_order_items':
        _part('purchase_orders', incoming['order_id']);
      // Transfers, papers about them, stocktake lines (app 2.0.2).
      case 'stock_transfers':
        (await _own(table, uuid))?.kind = 'transfer';
      case 'stock_transfer_items':
        _part('stock_transfers', incoming['transfer_id']);
      case 'transfer_receipts':
        (await _own(table, uuid))?.kind = 'transfer_receipt';
      case 'transfer_receipt_items':
        _part('transfer_receipts', incoming['receipt_id']);
      case 'stocktake_lines':
        if (incoming['stocktake_id'] case final int take) {
          _paper('stocktakes', take)
            ..parts += 1
            ..kind ??= 'stocktake';
        }
      case 'supplier_transactions':
        if (incoming['purchase_return_id'] is int) {
          _part('purchase_returns', incoming['purchase_return_id']);
        } else if (incoming['purchase_id'] is int) {
          _part('purchases', incoming['purchase_id']);
        } else {
          (await _own(table, uuid))?.kind = 'supplier_entry';
        }
    }
  }

  /// A part of a part: the paper the line [id] of [lines] belongs to.
  Future<void> _partOf(
    String lines,
    String column,
    String table,
    Object? id,
  ) async {
    final rows = await _txn.query(
      lines,
      columns: [column],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isNotEmpty) _part(table, rows.first[column]);
  }

  /// A ledger entry: the debt of a sale, the credit of a return and the
  /// entry that takes a voided sale's debt back belong to their paper;
  /// every other one is a document of its own.
  Future<void> _entry(Uint8List uuid, Map<String, Object?> incoming) async {
    final type = incoming['type'];
    if (type == 'DEBT' && incoming['invoice_id'] is int) {
      return _part('invoices', incoming['invoice_id']);
    }
    if (type == 'RETURN' && incoming['return_id'] is int) {
      return _part('invoice_returns', incoming['return_id']);
    }
    var reversal = false;
    if (type == 'REVERSAL' && incoming['reverses_id'] is int) {
      reversal = true;
      final rows = await _txn.query(
        'debt_transactions',
        columns: ['type', 'invoice_id', 'return_id'],
        where: 'id = ?',
        whereArgs: [incoming['reverses_id']],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final of = rows.first;
        if (of['type'] == 'DEBT' && of['invoice_id'] is int) {
          return _part('invoices', of['invoice_id']);
        }
        if (of['type'] == 'RETURN' && of['return_id'] is int) {
          return _part('invoice_returns', of['return_id']);
        }
      }
    }
    final paper = await _own('debt_transactions', uuid);
    if (paper == null) return;
    paper.kind = type == 'PAYMENT' ? 'payment' : 'debt';
    if (reversal) paper.extra['reversal'] = 1;
  }

  /// The device's row was merged into the one the shop has ([local]: as it
  /// was; [diff]: the columns that took the device's value).
  void merged(
    String table,
    Map<String, Object?> local,
    Map<String, Object?> diff,
  ) {
    final id = local['id'];
    if (id is! int || diff.isEmpty) return;
    switch (table) {
      case 'invoices':
        final paper = _paper(table, id);
        if (diff['voided_at'] != null && local['voided_at'] == null) {
          paper.kind = 'void';
        } else if (paper.kind == null) {
          paper
            ..kind = 'sale'
            ..extra['changed'] = 1;
        }
      case 'invoice_returns':
        final paper = _paper(table, id);
        if (paper.kind == null) {
          paper
            ..kind = 'return'
            ..extra['changed'] = 1;
        }
      case 'purchase_orders':
        final paper = _paper(table, id);
        if (diff['cancelled_at'] != null && local['cancelled_at'] == null) {
          paper.kind = 'order_cancel';
        } else {
          paper.kind ??= 'order';
        }
      case 'purchases':
        final paper = _paper(table, id);
        if (diff['voided_at'] != null && local['voided_at'] == null) {
          paper.kind = 'purchase_void';
        } else if (paper.kind == null) {
          paper
            ..kind = 'purchase'
            ..extra['changed'] = 1;
        }
      case 'shifts':
        _paper(table, id).kind ??= 'shift';
      case 'expenses':
        _paper(table, id)
          ..kind = 'expense'
          ..extra['op'] = 'edit';
      case 'shift_cash':
        _part('shifts', local['shift_id']);
    }
  }

  /// A delete of the device's was carried out ([local]: the row as it was).
  void deleted(String table, Map<String, Object?> local) {
    if (table != 'expenses') return;
    _paper(table, SyncSchema.uuidText(local['uuid']))
      ..kind = 'expense'
      ..extra['op'] = 'delete'
      ..gone = local;
  }

  /// THE DEVICE CHANGED A ROW THIS DEVICE HAD — AND HAS DELETED SINCE (its
  /// tombstone is here, or the device says "changed, not made"
  /// ([WireRow.cols]) of a row that is not here): the delete stands, the row
  /// does not come back. A document is shown to the owner all the same,
  /// with what the device held of it.
  void deletedHere(String table, WireRow row) {
    final kind = switch (table) {
      'invoices' => row.values['voided_at'] != null ? 'void' : 'sale',
      'invoice_returns' => 'return',
      'debt_transactions' =>
        row.values['type'] == 'PAYMENT' ? 'payment' : 'debt',
      'expenses' => 'expense',
      'shifts' => 'shift',
      _ => null,
    };
    if (kind == null) return;
    _paper(table, row.uuidHex)
      ..kind = kind
      ..gone = {...row.values, 'uuid': row.uuid}
      ..extra['gone'] = 1
      ..extra['held'] = {
        for (final MapEntry(:key, :value) in row.values.entries)
          if (value != null &&
              !SyncSchema.bookkeepingColumns.contains(key) &&
              value is! Uint8List)
            key: value,
      };
  }

  /// THE DEVICE DELETED AN INVOICE THE SHOP KEEPS (app 1.4.4; [local]: the
  /// invoice here — a device never deletes an invoice on the main device,
  /// `SyncSpec.clientDeletable`). Said once per invoice, on the review list,
  /// with the returns that went with the delete there and never arrived
  /// ([write]).
  void deleteKept(Map<String, Object?> local) {
    final id = local['id'];
    if (id is int) _kept[id] = local;
  }

  final Map<int, Map<String, Object?>> _kept = {};

  /// …AN INVOICE THIS DEVICE DOES NOT HAVE (YET): another device may still
  /// bring it — a counter that held it reconciles after a promote and
  /// deletes nothing (app 1.4.4). It is written down ([deleteKeptPrefix]);
  /// the invoice that arrives later, by whatever way, is put on the review
  /// list then (`SyncReceiver`).
  void deleteAbsent(String uuidHex) => _absent.add(uuidHex);

  final Set<String> _absent = {};

  /// MAIN DEVICE (`sync_state`, app 1.4.4): `delkept:<invoice uuid>` — an
  /// invoice a hand-in deleted that was not here: JSON `device`,
  /// `device_name`, `since` (its returns are found from the device's own
  /// lines after that audit line). Goes with the main device on a move.
  static const String deleteKeptPrefix = 'delkept:';

  /// THE RETURNS OF INVOICE [invoiceNo] THAT WENT WITH ITS DELETE ON THE
  /// DEVICE: the record of each return made of it (its `INVOICE_RETURN`
  /// line — handed in with everything else and older than the delete, so
  /// it arrives first, or here long since) whose return is not here. Any
  /// such line counts, however old: a return goes only with its invoice,
  /// and an invoice number is the shop's once.
  Future<List<Map<String, Object?>>> _lostReturns(Object? invoiceNo) =>
      lostReturns(_txn, invoiceNo, 0);

  /// [_lostReturns] for any transaction: the device's `INVOICE_RETURN` lines
  /// after audit line [since].
  static Future<List<Map<String, Object?>>> lostReturns(
    DatabaseExecutor txn,
    Object? invoiceNo,
    int since,
  ) async {
    if (invoiceNo is! int) return const [];
    final out = <Map<String, Object?>>[];
    final seen = <Object?>{};
    for (final row in await txn.rawQuery(
      'SELECT details FROM audit_log WHERE action = ? AND id > ? '
      'AND (details LIKE ? OR details LIKE ?) ORDER BY id',
      [
        AuditAction.invoiceReturn.db,
        since,
        '%"invoice_no":$invoiceNo,%',
        '%"invoice_no":$invoiceNo}%',
      ],
    )) {
      final text = row['details'];
      if (text is! String) continue;
      final Object? details;
      try {
        details = jsonDecode(text);
      } on FormatException {
        continue;
      }
      if (details is! Map || details['invoice_no'] != invoiceNo) continue;
      final number = details['return_no'];
      if (number is! int || !seen.add(number)) continue;
      final here = await txn.rawQuery(
        'SELECT 1 FROM invoice_returns WHERE return_no = ? LIMIT 1',
        [number],
      );
      if (here.isNotEmpty) continue;
      out.add({
        'return_no': number,
        'amount': details['amount'],
        'method': details['method'],
        'on_account': details['on_account'],
      });
    }
    return out;
  }

  /// A card the device sold was taken as sold ([local]: the main device's
  /// row as it was, [incoming]: the device's).
  void cardSold(Map<String, Object?> local, Map<String, Object?> incoming) {
    final invoice = incoming['invoice_id'] ?? local['invoice_id'];
    if (invoice is int) {
      _paper('invoices', invoice).cards++;
    } else if (local['id'] case final int id) {
      _paper('voucher_codes', id).cards++;
    }
  }

  static const Map<String, String> _entityTypes = {
    'invoices': 'invoice',
    'invoice_returns': 'return',
    'debt_transactions': 'debt_entry',
    'expenses': 'expense',
    'shifts': 'shift',
    'voucher_codes': 'code',
    'stock_movements': 'stock',
    'purchases': 'purchase',
    'purchase_returns': 'purchase_return',
    'purchase_orders': 'order',
    'supplier_transactions': 'supplier_entry',
    'stock_transfers': 'transfer',
    'transfer_receipts': 'transfer_receipt',
    'stocktakes': 'stocktake',
  };

  /// The number of a paper as it is read ("B-12").
  static String? _docOf(Object? number, Object? prefix) => number is int
      ? documentFileNumber(
          seriesNumberOf(number),
          shownPrefixOf(prefix as String?, number),
        )
      : null;

  Future<String?> _nameOf(String table, Object? id) async {
    if (id is! int) return null;
    final rows = await _txn.query(
      table,
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  /// THE BATCH IS IN (the sync triggers run again): one line per document
  /// it brought, each on the review list; and the running count of the
  /// hand-in. [written]: rows the batch wrote. Returns how many lines.
  Future<int> write({required int written}) async {
    final audit = AuditRepository(_txn);
    var lines = 0;
    for (final paper in _papers.values) {
      final type = _entityTypes[paper.table];
      if (type == null) continue;
      final id = paper.id is int ? paper.id as int : null;
      var row = paper.gone;
      if (id != null) {
        // One line per document: its parts may arrive after it. (Of THIS
        // device: another removed device may have handed the same paper in
        // before — app 1.4.4, an old main device hands in what a counter
        // gave it, chaos seed 1002 of `SOUQI_14D=all`.)
        final known = await _txn.rawQuery(
          'SELECT 1 FROM audit_log WHERE entity_id = ? AND entity_type = ? '
          'AND action = ? AND id > ? AND (details LIKE ? OR details LIKE ?) '
          'LIMIT 1',
          [
            id,
            type,
            AuditAction.syncHandedIn.db,
            _since,
            '%"device":$device,%',
            '%"device":$device}%',
          ],
        );
        if (known.isNotEmpty) continue;
        final rows = await _txn.query(
          paper.table,
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) continue;
        row = rows.first;
      }
      if (row == null) continue;
      final details = <String, Object?>{};
      var kind = paper.kind;
      switch (paper.table) {
        case 'invoices':
          // Only parts of it came: the rest of a sale, or its cards.
          kind ??= paper.parts == 0 && paper.cards > 0
              ? 'card'
              : (row['voided_at'] != null ? 'void' : 'sale');
          details
            ..['invoice_no'] = row['invoice_no']
            ..['amount'] = row['total_base_minor']
            ..['customer'] = row['customer_name'] ??
                await _nameOf('customers', row['customer_id'])
            ..['voided'] =
                kind == 'sale' && row['voided_at'] != null ? 1 : null;
        case 'invoice_returns':
          kind ??= 'return';
          details
            ..['return_no'] = row['return_no']
            ..['invoice_no'] = row['invoice_no']
            ..['amount'] = row['refund_base_minor']
            ..['customer'] = row['customer_name'] ??
                await _nameOf('customers', row['customer_id']);
        case 'debt_transactions':
          kind ??= row['type'] == 'PAYMENT' ? 'payment' : 'debt';
          details
            ..['receipt_no'] = row['receipt_no']
            ..['amount'] = row['amount_base_minor']
            ..['direction'] = row['direction']
            ..['entry'] = row['type']
            ..['customer'] = await _nameOf('customers', row['customer_id']);
        case 'expenses':
          kind ??= 'expense';
          details
            ..['amount'] = row['amount_base_minor']
            ..['label'] =
                await _nameOf('expense_categories', row['category_id'])
            ..['note'] = row['note'];
        case 'shifts':
          kind ??= 'shift';
          details
            ..['shift_no'] = row['shift_no']
            ..['user'] = row['user_name']
            ..['open'] = row['closed_at'] == null ? 1 : null;
        case 'voucher_codes':
          kind = 'card';
          details['invoice_no'] = row['sold_invoice_no'];
        case 'purchases':
          kind ??= row['voided_at'] != null ? 'purchase_void' : 'purchase';
          details
            ..['doc'] = _docOf(row['purchase_no'], row['series_prefix'])
            ..['supplier'] = row['supplier_name']
            ..['cash_amount'] = row['total_minor']
            ..['currency'] = row['currency_code'];
        case 'purchase_orders':
          kind ??= row['cancelled_at'] != null ? 'order_cancel' : 'order';
          details
            ..['doc'] = _docOf(row['order_no'], row['series_prefix'])
            ..['supplier'] = row['supplier_name'];
        case 'purchase_returns':
          kind ??= 'purchase_return';
          details
            ..['doc'] = _docOf(row['return_no'], row['series_prefix'])
            ..['supplier'] = row['supplier_name']
            ..['cash_amount'] = row['total_minor']
            ..['currency'] = row['currency_code'];
        case 'supplier_transactions':
          kind = 'supplier_entry';
          details
            ..['doc'] = _docOf(row['receipt_no'], row['series_prefix'])
            ..['entry'] = row['type']
            ..['supplier'] = await _nameOf('suppliers', row['supplier_id'])
            ..['cash_amount'] = row['amount_minor']
            ..['currency'] = row['currency_code'];
        case 'stock_transfers':
          kind ??= 'transfer';
          details['doc'] = _docOf(row['transfer_no'], row['series_prefix']);
        case 'transfer_receipts':
          kind ??= 'transfer_receipt';
          final head = await _txn.query(
            'stock_transfers',
            columns: ['transfer_no', 'series_prefix'],
            where: 'id = ?',
            whereArgs: [row['transfer_id']],
            limit: 1,
          );
          details
            ..['doc'] = _docOf(row['receipt_no'], row['series_prefix'])
            ..['entry'] = row['kind']
            ..['transfer'] = head.isEmpty
                ? null
                : _docOf(head.first['transfer_no'], head.first['series_prefix']);
        case 'stocktakes':
          kind = 'stocktake';
          details
            ..['label'] = row['name']
            ..['lines'] = paper.parts;
        case 'stock_movements':
          kind = 'stock';
          details
            ..['movement'] = row['type']
            ..['label'] = await _nameOf('products', row['product_id'])
            ..['unit'] = row['base_unit_name']
            ..['qty'] = row['counted_thousandths'] ?? row['qty_thousandths'];
      }
      final line = await audit.log(
        AuditAction.syncHandedIn,
        entityType: type,
        entityId: id,
        details: {
          'kind': kind,
          ...details,
          ...paper.extra,
          'cards': paper.cards == 0 ? null : paper.cards,
          'rest': paper.kind == null && kind != 'card' ? 1 : null,
          'table': paper.table,
          'row': SyncSchema.uuidText(row['uuid']),
          'device': device,
          'device_name': _name,
        },
      );
      await ReviewList.open(_txn, line);
      lines++;
    }
    _papers.clear();
    for (final MapEntry(key: id, value: local) in _kept.entries) {
      // One line per invoice and hand-in: the delete may come again (a
      // batch cut before its answer).
      final known = await _txn.rawQuery(
        'SELECT 1 FROM audit_log WHERE entity_id = ? AND entity_type = ? '
        'AND action = ? AND id > ? AND (details LIKE ? OR details LIKE ?) '
        'LIMIT 1',
        [
          id,
          'invoice',
          AuditAction.syncDeleteKept.db,
          _since,
          '%"device":$device,%',
          '%"device":$device}%',
        ],
      );
      if (known.isNotEmpty) continue;
      final rows = await _txn.query(
        'invoices',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final row = rows.isEmpty ? local : rows.first;
      final returns = await _lostReturns(row['invoice_no']);
      final line = await audit.log(
        AuditAction.syncDeleteKept,
        entityType: 'invoice',
        entityId: id,
        details: {
          'invoice_no': row['invoice_no'],
          'amount': row['total_base_minor'],
          'customer': row['customer_name'] ??
              await _nameOf('customers', row['customer_id']),
          'returns': returns.isEmpty ? null : returns,
          'table': 'invoices',
          'row': SyncSchema.uuidText(row['uuid']),
          'device': device,
          'device_name': _name,
        },
      );
      await ReviewList.open(_txn, line);
    }
    _kept.clear();
    for (final hex in _absent) {
      await SyncStore(_txn).write(
        '$deleteKeptPrefix$hex',
        jsonEncode({'device': device, 'device_name': ?_name, 'since': _since}),
      );
    }
    _absent.clear();
    final store = SyncStore(_txn);
    if (lines > 0) {
      final key = SyncStore.deviceKey(device, HandInDesk.documentsName);
      await store.write(key, await store.readInt(key) + lines);
    }
    if (written > 0) {
      final key = SyncStore.deviceKey(device, HandInDesk.rowsName);
      await store.write(key, await store.readInt(key) + written);
    }
    return lines;
  }

  /// THE DEVICE HAS SENT EVERYTHING AND IS RETIRED (inside the transaction
  /// that settled what still waited): the main device forgets what it kept
  /// for it and writes down, once, that it is done. [dropped]: rows that
  /// could not be written even now — each is in the audit log.
  ///
  /// `gone:<N>` STAYS, as the line of the device's log the main device had
  /// everything up to: every later refusal says it
  /// ([HandInDesk.retiredPosition]) — the device whose answer to "retire"
  /// was lost learns from it that nothing of it is missing.
  Future<void> retire({required int nowMs, int dropped = 0}) async {
    final store = SyncStore(_txn);
    final documents = await store.readInt(
      SyncStore.deviceKey(device, HandInDesk.documentsName),
    );
    final rows =
        await store.readInt(SyncStore.deviceKey(device, HandInDesk.rowsName));
    final at = await store.read(HandInDesk.goneKey(device));
    await HandInDesk._forget(store, device);
    await store.write(HandInDesk.goneKey(device), at);
    await store.write(HandInDesk.retiredKey(device), nowMs);
    await AuditRepository(_txn).log(
      AuditAction.deviceHandIn,
      entityType: 'device',
      details: {
        'device_no': device,
        'name': _name,
        'documents': documents,
        'rows': rows,
        'dropped': dropped == 0 ? null : dropped,
      },
    );
  }
}

class _Paper {
  _Paper(this.table, this.id);

  final String table;

  /// The row's id here — or, for a row that was deleted, its uuid as text.
  final Object id;

  /// Set when the paper's own row came with the batch.
  String? kind;
  int parts = 0;
  int cards = 0;
  final Map<String, Object?> extra = {};
  Map<String, Object?>? gone;
}

/// THE OWNER'S ANSWER TO A WHOLE HAND-IN: "OK for all of «device»".
class HandInReview {
  HandInReview(this._db);

  final Database _db;

  /// Every handed-in document of device [deviceNo] that waits on the review
  /// list leaves it — ONE transaction, ONE line of the audit log
  /// ([AuditAction.reviewDecision] with how many). Returns how many.
  Future<int> keepAll(int deviceNo, {String? approvedBy}) =>
      _db.transaction((txn) async {
        final keys = await SyncStore(txn).readPrefix(ReviewList.prefix);
        final byId = <int, String>{
          for (final key in keys.keys)
            if (int.tryParse(key.substring(ReviewList.prefix.length))
                case final int id)
              id: key,
        };
        final ids = byId.keys.toList();
        final mine = <String>[];
        String? name;
        for (var i = 0; i < ids.length; i += 400) {
          final part = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
          for (final row in await txn.rawQuery(
            'SELECT id, details FROM audit_log WHERE action = ? AND id IN '
            '(${List.filled(part.length, '?').join(', ')})',
            [AuditAction.syncHandedIn.db, ...part],
          )) {
            final text = row['details'];
            if (text is! String) continue;
            final Object? details;
            try {
              details = jsonDecode(text);
            } on FormatException {
              continue;
            }
            if (details is! Map || details['device'] != deviceNo) continue;
            mine.add(byId[row['id']]!);
            final said = details['device_name'];
            if (said is String && said.isNotEmpty) name ??= said;
          }
        }
        if (mine.isEmpty) return 0;
        for (var i = 0; i < mine.length; i += 400) {
          final part =
              mine.sublist(i, i + 400 > mine.length ? mine.length : i + 400);
          await txn.delete(
            'sync_state',
            where: 'key IN (${List.filled(part.length, '?').join(', ')})',
            whereArgs: part,
          );
        }
        await AuditRepository(txn).log(
          AuditAction.reviewDecision,
          entityType: 'review',
          details: {
            'about': AuditAction.syncHandedIn.db,
            'decision': 'keep',
            'count': mine.length,
            'device': deviceNo,
            'device_name': name,
            'approved_by': approvedBy,
          },
        );
        return mine.length;
      });
}

/// Where a device that was removed from its shop stands.
enum RemovedPhase {
  /// Not removed (or not a device of a shop at all).
  no,

  /// Removed; the main device has not said yet that it has everything.
  /// Connecting to it once more hands in what is left.
  handingIn,

  /// The main device has everything this device made, and has retired it.
  handedIn,

  /// THE MAIN DEVICE HOLDS THIS DEVICE FOR RETIRED, AND RECORDS ARE STILL
  /// ONLY HERE (it cannot happen through the hand-in itself — a main device
  /// put back from an old backup, say). Nothing was dropped: the records
  /// are in this device's data, and the screen says so.
  stranded,
}

/// What a removed device knows about its hand-in.
class RemovedStatus {
  const RemovedStatus({
    required this.phase,
    this.backlog = 0,
    this.unsent = 0,
    this.replacedBy,
  });

  /// THIS PHONE WAS THE MAIN DEVICE and was replaced (app 1.4.4): the name
  /// of the device that is the main device now (null: a removed counter).
  final String? replacedBy;

  bool get wasMain => replacedBy != null;

  static const RemovedStatus none = RemovedStatus(phase: RemovedPhase.no);

  final RemovedPhase phase;

  /// Records it had not sent when it learned that it was removed.
  final int backlog;

  /// Records the main device has not acknowledged yet.
  final int unsent;

  /// Records the main device has taken since.
  int get handedIn => backlog > unsent ? backlog - unsent : 0;

  bool get isRemoved => phase != RemovedPhase.no;
}

/// THE REMOVED DEVICE'S SIDE (app 1.4.3). See [HandInDesk].
///
/// What it remembers is in its own `sync_state`: [key] (1 = removed, the
/// hand-in is not finished; 2 = handed in and retired; 3 = stranded) and
/// [backlogKey]. "Leave the shop" forgets both (`SyncStore.clear`) and
/// opens the database again (`ro_mask` 0).
class RemovedDevice {
  RemovedDevice._();

  static const String key = 'removed';
  static const String backlogKey = 'removed_n';

  /// THIS PHONE WAS THE MAIN DEVICE AND WAS REPLACED (app 1.4.4): JSON
  /// `by` (the number of the main device now) and `name`. It hands in
  /// like a removed device and is retired; the screens say who replaced it.
  static const String formerMainKey = 'oldmain';

  static const int _handingIn = 1;
  static const int _handedIn = 2;
  static const int _stranded = 3;

  /// `local_state.ro_mask` of a removed device: EVERY table of the shop.
  /// (Settings that stay on the device are not the shop's and stay
  /// writable — `SyncSchema`'s guard leaves them out.)
  static int get readOnlyMask {
    var mask = 0;
    for (final number in SyncSchema.tableNo.values) {
      mask |= 1 << number;
    }
    return mask;
  }

  static Future<bool> isRemoved(DatabaseExecutor db) async =>
      await SyncStore(db).readInt(key) != 0;

  /// It was the main device and was replaced (app 1.4.4, [formerMainKey]).
  static Future<bool> wasMain(DatabaseExecutor db) async =>
      await SyncStore(db).read(formerMainKey) != null;

  static Future<RemovedStatus> status(DatabaseExecutor db) async {
    final store = SyncStore(db);
    final phase = switch (await store.readInt(key)) {
      _handingIn => RemovedPhase.handingIn,
      _handedIn => RemovedPhase.handedIn,
      _stranded => RemovedPhase.stranded,
      _ => RemovedPhase.no,
    };
    if (phase == RemovedPhase.no) return RemovedStatus.none;
    final former = await store.readString(formerMainKey);
    String? replacedBy;
    if (former != null) {
      try {
        final json = jsonDecode(former);
        if (json is Map) {
          final name = json['name'];
          replacedBy = name is String && name.isNotEmpty ? name : '${json['by']}';
        }
      } on FormatException {
        replacedBy = '';
      }
    }
    return RemovedStatus(
      phase: phase,
      backlog: await store.readInt(backlogKey),
      unsent: (await SyncRepository(db).pendingUploads()).shown,
      replacedBy: replacedBy,
    );
  }

  /// THIS DEVICE LEARNS THAT IT WAS REMOVED — one transaction: it is
  /// written down, and from now on the database refuses every write to a
  /// shop table. Transactions are serial: a sale either committed before
  /// this (it is in the log, and is handed in) or is refused. So the log
  /// only ever shrinks from here.
  static Future<void> freeze(Database db) =>
      db.transaction((txn) => freezeIn(txn));

  /// [freeze], inside the caller's transaction. [recount]: what is unsent
  /// is counted again (a replaced old main device whose log has just
  /// become its outbox — app 1.4.4).
  static Future<void> freezeIn(
    DatabaseExecutor txn, {
    bool recount = false,
  }) async {
    final store = SyncStore(txn);
    if (await store.readInt(key) == 0 || recount) {
      if (await store.readInt(key) == 0) await store.write(key, _handingIn);
      await store.write(
        backlogKey,
        (await SyncRepository(txn).pendingUploads()).shown,
      );
    }
    await txn.update(
      'local_state',
      {'ro_mask': readOnlyMask},
      where: 'id = 1',
    );
  }

  /// THE MAIN DEVICE GREETED THIS DEVICE AS A DEVICE OF THE SHOP: whatever
  /// it believed about having been removed is over (it was added again in
  /// place, the main device was put back to a time before the removal). It
  /// writes like any client again. Returns whether anything changed.
  static Future<bool> welcomed(Database db) async {
    if (!await isRemoved(db)) return false;
    await db.transaction((txn) async {
      final store = SyncStore(txn);
      await store.write(key, null);
      await store.write(backlogKey, null);
      await txn.update(
        'local_state',
        {'ro_mask': await FieldCopy.clientMask(txn)},
        where: 'id = 1',
      );
    });
    return true;
  }

  /// THE HAND-IN, on a connection the main device answered with `handin`:
  /// this device stops writing, sends its whole log ([pushAll] — exactly
  /// the upload of every other day) and asks to be retired ([retire]: the
  /// question, with this device's position). Returns when the main device
  /// has said that it has everything.
  ///
  /// [hubHas]: the line of this device's log the main device has
  /// everything up to — it knows better than this device does. A cut
  /// anywhere ends this with the link's error; the next connection goes on
  /// from where the main device is.
  ///
  /// A REPLACED OLD MAIN DEVICE (app 1.4.4) is told more: [strike] — every
  /// line of its log up to `upTo` the new main device has (what it had
  /// pulled of this log when it was promoted), and every line `skip`'s
  /// devices wrote (their own work: they have it) — those go, BEFORE
  /// anything is sent, and the rows they were about go up with the columns
  /// of the lines that are left (a row the new main device has, changed
  /// here since; never "made" again — [strikeLines]); and [beforeRetire]
  /// hands over its card key, pool and main-device state once everything
  /// is sent.
  static Future<void> handIn(
    Database db, {
    required Object? hubHas,
    required Future<void> Function() pushAll,
    required Future<Map<String, Object?>> Function(Map<String, Object?> with_)
        retire,
    ({int upTo, List<int> skip})? strike,
    Future<void> Function()? beforeRetire,
    DateTime Function() now = DateTime.now,
  }) async {
    await freeze(db);
    final store = SyncStore(db);
    final outbox = SyncOutbox(db);
    if (strike != null) {
      await strikeLines(db, upTo: strike.upTo, skip: strike.skip);
    }
    var there = hubHas;
    for (var round = 0;; round++) {
      if (there is int && there != await store.readInt(SyncStore.pushed)) {
        await outbox.acknowledge(there, now: now());
      }
      await pushAll();
      if (beforeRetire != null) await beforeRetire();
      final answer = await retire({
        'at': await store.readInt(SyncStore.pushed),
        'cursor': await store.readInt(SyncStore.cursor),
      });
      if (answer['ok'] == 1) break;
      // The main device is somewhere else in this device's log: from there.
      if (answer['why'] != 'position' || round >= 3) {
        throw const SyncRefusedException(SyncRefusal.protocol);
      }
      there = answer['pushed'];
    }
    await store.write(key, _handedIn);
  }

  /// A REPLACED OLD MAIN DEVICE'S LOG BECOMES THE OUTBOX OF WHAT THE NEW
  /// MAIN DEVICE MAY LACK (app 1.4.4): every line up to [upTo] goes (the
  /// new main device had pulled it), and every line of a device in [skip]
  /// (its own work, which it has). Nothing is acknowledged by this: a line
  /// is simply not this device's to send — but for the invoices it deleted
  /// ([sayInvoiceDeletesAgain]). The position moves to [upTo] when it is
  /// below. Idempotent — the same words again strike nothing.
  ///
  /// WHY NOT `SyncOutbox.acknowledge`: that keeps the line that MADE a row
  /// whose later change is still unsent (a counter's outbox: the main
  /// device may never have had the row). Here the new main device had nearly
  /// every row a struck line made — or deleted it since: a row it deleted
  /// must come up as "changed", never as "made", or it would come back. (One
  /// it never had, its connection cut before the row's newest line, is taken
  /// all the same: `_Receive._upsert`.)
  static Future<void> strikeLines(
    Database db, {
    required int upTo,
    List<int> skip = const [],
  }) =>
      db.transaction((txn) async {
        await txn.rawDelete(
          'DELETE FROM change_log WHERE seq <= ?'
          '${skip.isEmpty ? '' : ' OR device_no IN '
              '(${List.filled(skip.length, '?').join(', ')})'}',
          [upTo, ...skip],
        );
        await sayInvoiceDeletesAgain(txn);
        final store = SyncStore(txn);
        if (await store.readInt(SyncStore.pushed) < upTo) {
          await store.write(SyncStore.pushed, upTo);
        }
      });

  /// EVERY INVOICE A REPLACED OLD MAIN DEVICE DELETED IS HANDED IN AS
  /// DELETED, whatever of its log is struck: the new main device may have
  /// pulled the delete without the invoice being gone from the shop (a
  /// counter that never heard of it brought it back). So after every strike
  /// the deletes that lost their line get a new one, at the end of the log.
  /// This device's own idea of what the new main device had pulled can be
  /// BEHIND the truth (the connection ended before it was told): the line of
  /// a delete then outlived the first strike and fell to the second — and
  /// the shop kept a deleted sale without a word (chaos seed 27368).
  /// A delete the new main device has acknowledged has no tombstone here any
  /// more, so nothing is said twice for ever.
  static Future<void> sayInvoiceDeletesAgain(DatabaseExecutor txn) async {
    final identity = (await SyncRepository(txn).identity())!;
    await txn.rawInsert(
      'INSERT INTO change_log (tbl, row_uuid, op, at, device_no) '
      'SELECT d.tbl, d.row_uuid, ?, ${SyncSchema.shopNowSql}, ? '
      'FROM deleted_rows d WHERE d.tbl = ? AND NOT EXISTS (SELECT 1 '
      'FROM change_log c WHERE c.tbl = d.tbl AND c.row_uuid = d.row_uuid)',
      [
        SyncSchema.opDelete,
        identity.deviceNo,
        SyncSchema.tableNo['invoices'],
      ],
    );
  }

  /// THE MAIN DEVICE REFUSED THIS DEVICE AS REMOVED ([said]: what came with
  /// the refusal). Returns what the refusal means here:
  /// - `handed_in` 1: the main device has retired this device and nothing
  ///   is unsent — it has everything (also when the answer to "retire" was
  ///   lost: the log could not grow meanwhile);
  /// - `unsent` N: retired, and N records are still only here
  ///   ([RemovedPhase.stranded]) — nothing is dropped;
  /// - neither: not retired yet — the next connection hands in.
  ///
  /// The refusal of a retired device says where the main device is in this
  /// device's log (`pushed`): what lies at or below it the main device has
  /// (the answer to the last batch or to "retire" may never have come), and
  /// is acknowledged here; what lies above it is not on the main device,
  /// and stays here.
  static Future<Map<String, Object?>> refused(
    Database db,
    Map<String, Object?> said, {
    DateTime Function() now = DateTime.now,
  }) async {
    await freeze(db);
    if (said['retired'] != 1) return said;
    final there = said['pushed'];
    final store = SyncStore(db);
    if (there is int && there > await store.readInt(SyncStore.pushed)) {
      await SyncOutbox(db).acknowledge(there, now: now());
    }
    final unsent = await SyncRepository(db).pendingUploads();
    if (unsent.isEmpty) {
      await store.write(key, _handedIn);
      return {...said, 'handed_in': 1};
    }
    await store.write(key, _stranded);
    return {...said, 'unsent': unsent.shown};
  }
}
