import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/licensing/license_status.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/debt.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/sync_spec.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'debt_repository.dart';
import 'pricing_repository.dart';
import 'sync_repository.dart';

/// Why two customers are not merged, or a merge is not taken back.
enum CustomerMergeRefusal {
  /// One customer cannot be merged with itself.
  same,

  /// One of the two is not there (any more).
  missing,

  /// The customer to merge away was merged already.
  alreadyMerged,

  /// The customer to keep was itself merged into another one — the merge
  /// goes to that one; and a merge INTO a customer that has since been
  /// merged away is taken back only after that later merge is.
  keptIsMerged,

  /// Nothing to take back: this customer was not merged.
  notMerged,

  /// This main device knows the merge only from the audit log (it became
  /// the main device without the old one's state): it is undone once the
  /// old main device has handed its record over.
  notHere,
}

class CustomerMergeException implements Exception {
  const CustomerMergeException(this.reason);

  final CustomerMergeRefusal reason;

  @override
  String toString() => 'CustomerMergeException(${reason.name})';
}

/// One side of a merge on a customer's page: the other customer, and
/// whether the merge can be undone HERE (false: this main device knows it
/// only from the audit log — `CustomerMergeRepository.rebuild`).
typedef MergedCustomer = ({int id, String name, bool undoable});

/// What the customer page shows about merges of one customer.
class CustomerMergeInfo {
  const CustomerMergeInfo({this.mergedInto, this.absorbed = const []});

  /// This customer was merged away: the customer that has everything now.
  /// Null = it was not.
  final MergedCustomer? mergedInto;

  /// The customers that were merged INTO this one, newest merge first.
  final List<MergedCustomer> absorbed;

  bool get isEmpty => mergedInto == null && absorbed.isEmpty;
}

/// TWO CUSTOMERS THAT ARE ONE PERSON BECOME ONE (app 1.4.3,
/// docs/sync-design.md Q12) — on the main device of a shop (or on a device
/// on its own), in ONE transaction.
///
/// WHAT MOVES TO THE CUSTOMER THAT IS KEPT:
/// - the merged customer's ACCOUNTS (`customer_accounts.customer_id`), its
///   INVOICES and RETURNS (`customer_id`; what a paper printed — name,
///   phone — never changes) and the CARDS sold to it
///   (`voucher_codes.sold_customer_id`);
/// - its SPECIAL PRICES, copied to the kept customer unless that one has
///   its own for the same product and unit (its own stays);
/// - ITS BALANCE, by two ledger entries of type ADJUSTMENT: one brings the
///   merged customer to zero, one puts the same amount on the kept one
///   (due when the merged customer's oldest unpaid debt was due). A LEDGER
///   ROW IS NEVER POINTED AT ANOTHER CUSTOMER: the merged customer's
///   history stays its own, readable, and adds up to zero. No entries when
///   it owed nothing and was owed nothing.
/// The kept customer's empty phone, address and notes are filled from the
/// merged one, and the merged one is switched off. Everything written is
/// an ordinary change of the main device: it travels to every device.
///
/// LATE ARRIVALS ([absorbLate]): a device that was apart still sells to
/// the merged customer, takes a payment from it, makes it an account. The
/// main device remembers `merged:<uuid>` → the kept customer; after a
/// batch that brought rows for a merged customer they are moved the same
/// way and its balance is brought to zero again by a new pair of entries.
/// MONEY NEVER STAYS ON A SWITCHED-OFF TWIN.
///
/// UNDO ([undo]) puts back exactly what the merge and its late arrivals
/// moved (`merge:<uuid>`: the uuids) — only rows that still point at the
/// kept customer — and cancels every adjustment pair with REVERSAL entries
/// (the ledger is never rewritten). Both customers then owe what their OWN
/// papers say, to the minor unit. WHAT HAPPENED TO THE KEPT CUSTOMER SINCE
/// IS NOT TOUCHED: a payment taken from it after the merge stays its
/// payment — a payment is a receipt somebody holds. (M owed 300, K owed
/// 500; merged: K owes 800. K pays 600: K owes 200. Undo: M owes 300 again,
/// K is 100 in credit — the two still add up to 200, and the owner moves
/// the money with an ordinary entry if it was meant for M.)
class CustomerMergeRepository {
  CustomerMergeRepository(this._db, {this.guard});

  final Database _db;

  /// The license check of a new ledger entry (a merge writes two). Null =
  /// no licensing (a test).
  final LicenseGuard? guard;

  /// MAIN DEVICE: `merged:<uuid of the merged customer>` → the uuid (hex)
  /// of the customer it was merged into.
  static const String mergedPrefix = 'merged:';

  /// MAIN DEVICE: `merge:<uuid of the merged customer>` → what the merge
  /// moved, as JSON — what [undo] puts back.
  static const String recordPrefix = 'merge:';

  /// MAIN DEVICE: `mergeb:<uuid of the merged customer>` → what THIS device
  /// moved for a merge it knows only from the audit log ([rebuild]: it
  /// became the main device without the old one's state). JSON like a
  /// `merge:` record. Such a merge is not undone here — its own record is
  /// on the old main device — until that record arrives with the old main
  /// device's hand-over; then the two are put together ([sweep]).
  static const String rebuiltPrefix = 'mergeb:';

  /// The note of an adjustment entry when no screen worded one (a late
  /// arrival, a test): the other customer, in no language.
  static String plainNote(String otherName) => '⇄ «$otherName»';

  /// Merges customer [mergeId] into [keepId]. [noteMerged] / [noteKept]
  /// are what the two ledger entries say ("merged with «name»", in the
  /// shop's language — a screen words them); [approvedBy] is the manager
  /// who allowed it for a user who may not.
  ///
  /// Throws [HubOnlyException] on a client and [CustomerMergeException].
  Future<void> merge({
    required int keepId,
    required int mergeId,
    String? approvedBy,
    String? noteMerged,
    String? noteKept,
    Future<void> Function(Transaction txn)? alsoInTransaction,
  }) async {
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      await mergeIn(
        txn,
        keepId: keepId,
        mergeId: mergeId,
        approvedBy: approvedBy,
        noteMerged: noteMerged,
        noteKept: noteKept,
      );
      await alsoInTransaction?.call(txn);
    });
  }

  static Future<void> _mainDeviceOnly(DatabaseExecutor db) async {
    if (await SyncRepository(db).role() == DeviceRole.client) {
      throw const HubOnlyException();
    }
  }

  static Future<Map<String, Object?>?> _customer(
    DatabaseExecutor db, {
    int? id,
    Object? uuid,
  }) async {
    final rows = await db.query(
      'customers',
      where: id != null ? 'id = ?' : 'uuid = ?',
      whereArgs: [id ?? uuid],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  static String _hex(Object? uuid) => SyncSchema.uuidText(uuid);

  /// The customer (uuid, hex) that stands for [uuidHex] today: itself, or
  /// the one it was merged into — and so on, were that one merged too.
  static Future<String?> keptOf(DatabaseExecutor db, Object? uuidHex) async {
    if (uuidHex is! String) return null;
    final store = SyncStore(db);
    var hex = uuidHex;
    for (var hops = 0; hops < 32; hops++) {
      final next = await store.readString('$mergedPrefix$hex');
      if (next == null) break;
      hex = next;
    }
    return hex;
  }

  /// MAIN DEVICE: whether the customer [uuid] was merged into another one
  /// (and that was not taken back).
  static Future<bool> isMergedAway(DatabaseExecutor db, Object? uuid) async =>
      await SyncStore(db).read('$mergedPrefix${_hex(uuid)}') != null;

  static const List<(String, String, String)> _links = [
    ('accounts', 'customer_accounts', 'customer_id'),
    ('invoices', 'invoices', 'customer_id'),
    ('returns', 'invoice_returns', 'customer_id'),
    ('codes', 'voucher_codes', 'sold_customer_id'),
  ];

  /// [merge] inside the caller's transaction (the review list answers its
  /// line in the same one).
  static Future<void> mergeIn(
    Transaction txn, {
    required int keepId,
    required int mergeId,
    String? approvedBy,
    String? noteMerged,
    String? noteKept,
  }) async {
    await _mainDeviceOnly(txn);
    if (keepId == mergeId) {
      throw const CustomerMergeException(CustomerMergeRefusal.same);
    }
    final kept = await _customer(txn, id: keepId);
    final merged = await _customer(txn, id: mergeId);
    if (kept == null || merged == null) {
      throw const CustomerMergeException(CustomerMergeRefusal.missing);
    }
    final store = SyncStore(txn);
    final mergedHex = _hex(merged['uuid']);
    final keptHex = _hex(kept['uuid']);
    if (await store.read('$mergedPrefix$mergedHex') != null) {
      throw const CustomerMergeException(CustomerMergeRefusal.alreadyMerged);
    }
    if (await store.read('$mergedPrefix$keptHex') != null) {
      throw const CustomerMergeException(CustomerMergeRefusal.keptIsMerged);
    }
    final at = ShopClock.now();
    final record = <String, Object?>{
      'keep': keptHex,
      'at': at.toUtc().millisecondsSinceEpoch,
      'was_active': merged['is_active'],
      'note_merged': ?noteMerged,
      'note_kept': ?noteKept,
    };

    // ---- What points at the merged customer --------------------------------
    for (final (key, table, column) in _links) {
      final rows = await txn.query(
        table,
        columns: ['uuid'],
        where: '$column = ?',
        whereArgs: [mergeId],
      );
      if (rows.isEmpty) continue;
      await txn.update(
        table,
        {column: keepId},
        where: '$column = ?',
        whereArgs: [mergeId],
      );
      record[key] = [for (final row in rows) _hex(row['uuid'])];
    }

    // ---- Special prices: copied where the kept customer has none ------------
    final prices = await txn.rawQuery(
      'SELECT m.product_id, m.package_id, m.price_minor, p.uuid AS product, '
      'k.uuid AS package FROM customer_prices m '
      'JOIN products p ON p.id = m.product_id '
      'LEFT JOIN product_packages k ON k.id = m.package_id '
      'WHERE m.customer_id = ? AND NOT EXISTS (SELECT 1 FROM customer_prices o '
      'WHERE o.customer_id = ? AND o.product_id = m.product_id '
      'AND o.package_id = m.package_id)',
      [mergeId, keepId],
    );
    if (prices.isNotEmpty) {
      final pricing = PricingRepository(txn);
      for (final row in prices) {
        await pricing.setCustomerPrice(
          customerId: keepId,
          productId: row['product_id']! as int,
          packageId: row['package_id']! as int,
          priceMinor: row['price_minor']! as int,
        );
      }
      record['prices'] = [
        for (final row in prices)
          [
            _hex(row['product']),
            row['package'] == null ? '' : _hex(row['package']),
            row['price_minor'],
          ],
      ];
    }

    // ---- The balance ---------------------------------------------------------
    final moved = await _moveBalance(
      txn,
      mergeId: mergeId,
      keepId: keepId,
      noteMerged: noteMerged ?? plainNote(kept['name']! as String),
      noteKept: noteKept ?? plainNote(merged['name']! as String),
      at: at,
    );
    if (moved.entries.isNotEmpty) record['entries'] = [moved.entries];

    // ---- The two customers ---------------------------------------------------
    final filled = <String, Object?>{};
    bool empty(Object? value) => value == null || '$value'.trim().isEmpty;
    for (final column in const ['phone', 'address', 'notes']) {
      if (empty(kept[column]) && !empty(merged[column])) {
        filled[column] = merged[column];
      }
    }
    if (filled.isNotEmpty) {
      await txn.update(
        'customers',
        {
          ...filled,
          if (filled.containsKey('phone')) 'phone_norm': merged['phone_norm'],
        },
        where: 'id = ?',
        whereArgs: [keepId],
      );
      record['filled'] = filled;
    }
    if (merged['is_active'] != 0) {
      await txn.update(
        'customers',
        {'is_active': 0},
        where: 'id = ?',
        whereArgs: [mergeId],
      );
    }
    await store.write('$mergedPrefix$mergedHex', keptHex);
    await store.write('$recordPrefix$mergedHex', jsonEncode(record));
    await AuditRepository(txn).log(
      AuditAction.customerMerge,
      entityType: 'customer',
      entityId: keepId,
      details: {
        // (The two uuids: a device that becomes the main device without
        // this one's state rebuilds the merge from this line — [rebuild].)
        'row': mergedHex,
        'other': keptHex,
        'customer': kept['name'],
        'other_name': merged['name'],
        'amount': moved.balance == 0 ? null : moved.balance,
        'accounts': (record['accounts'] as List?)?.length,
        'invoices': (record['invoices'] as List?)?.length,
        'cards': (record['codes'] as List?)?.length,
        'approved_by': approvedBy,
      },
      at: at,
    );
  }

  /// Brings the balance of [mergeId] to zero and puts it on [keepId]: the
  /// uuids of the two entries (none when the balance was zero already).
  static Future<({int balance, List<String> entries})> _moveBalance(
    DatabaseExecutor txn, {
    required int mergeId,
    required int keepId,
    required String noteMerged,
    required String noteKept,
    required DateTime at,
  }) async {
    final balance = await DebtRepository.balanceIn(txn, mergeId);
    if (balance == 0) return (balance: 0, entries: const <String>[]);
    final amount = balance.abs();
    // A debt that moves stays as late as it was: the kept customer's entry
    // is due when the oldest unpaid debt of the merged one was.
    DateTime? dueAt;
    if (balance > 0) {
      final debits = await DebtRepository.debitsIn(txn, mergeId);
      var total = 0;
      for (final debit in debits) {
        total += debit.amountBaseMinor;
      }
      final unpaid = fifoUnpaid(debits, total > balance ? total - balance : 0);
      dueAt = unpaid.isEmpty ? null : unpaid.first.debit.dueAt;
    }
    final ids = [
      await DebtRepository.postAdjustment(
        txn,
        customerId: mergeId,
        amountBaseMinor: amount,
        increasesDebt: balance < 0,
        note: noteMerged,
        at: at,
        forMerge: true,
      ),
      await DebtRepository.postAdjustment(
        txn,
        customerId: keepId,
        amountBaseMinor: amount,
        increasesDebt: balance > 0,
        note: noteKept,
        at: at,
        dueAt: dueAt,
        forMerge: true,
      ),
    ];
    final entries = <String>[];
    for (final id in ids) {
      final rows = await txn.query(
        'debt_transactions',
        columns: ['uuid'],
        where: 'id = ?',
        whereArgs: [id],
      );
      entries.add(_hex(rows.first['uuid']));
    }
    return (balance: balance, entries: entries);
  }

  // ---- Late arrivals -------------------------------------------------------

  /// MAIN DEVICE, after a batch of a device was applied (triggers on): rows
  /// that arrived for a customer that was merged away meanwhile go where
  /// the merge sent everything else, and its balance is brought to zero
  /// again. Almost always there is no merged customer at all: one read.
  static Future<void> absorbLate(
    Transaction txn,
    Iterable<WireRow> rows,
  ) async {
    final store = SyncStore(txn);
    final merged = await store.readPrefix(mergedPrefix);
    if (merged.isEmpty) return;
    String? target(String? hex) =>
        hex == null ? null : merged['$mergedPrefix$hex'] as String?;
    // merged customer (hex) → table → the rows of the batch that name it.
    final late = <String, Map<String, List<Uint8List>>>{};
    for (final row in rows) {
      if (row.deleted) continue;
      String? customer;
      final table = row.table;
      if (row.table == 'customers') {
        // The merged customer itself, which this device did not have when
        // it learned of the merge: switched off ([_absorb]).
        if (target(row.uuidHex) != null) late[row.uuidHex] ??= {};
        continue;
      }
      if (row.table == 'debt_transactions') {
        customer = row.parents['customer_id'];
      } else {
        for (final (_, linked, column) in _links) {
          if (linked == row.table) customer = row.parents[column];
        }
      }
      if (target(customer) == null) continue;
      ((late[customer!] ??= {})[table] ??= []).add(row.uuid);
    }
    for (final MapEntry(key: hex, value: tables) in late.entries) {
      await _absorb(txn, store, merged, hex, tables);
    }
  }

  /// THE MERGES REACHED THIS MAIN DEVICE AFTER WHAT WAS WRITTEN ON THEIR
  /// CUSTOMERS (app 1.4.3): `merged:` / `merge:` came over from the main
  /// device this one took the shop from (`HubChange` — a hand-over, a
  /// move), while sales, payments and accounts of a merged customer had
  /// arrived here from devices that never heard of the merge. Every
  /// customer merged away is swept once: what still points at it goes to
  /// the customer that was kept and its balance is brought to zero, as for
  /// a late arrival ([absorbLate]) — recorded in its undo record, so that
  /// an undo here gives it all back. Nothing at all without merges.
  static Future<void> sweep(DatabaseExecutor txn) async {
    final store = SyncStore(txn);
    final merged = await store.readPrefix(mergedPrefix);
    if (merged.isEmpty) return;
    for (final MapEntry(:key, :value) in merged.entries) {
      if (value is! String) continue;
      final hex = key.substring(mergedPrefix.length);
      // The merge's own record came (a hand-over): what this device moved
      // while it knew the merge only from the log joins it — once.
      await _record(store, hex);
      final gone = await _customer(txn, uuid: SyncSchema.uuidFromText(hex));
      if (gone == null) continue;
      final tables = <String, List<Uint8List>>{};
      for (final (_, table, column) in _links) {
        final rows = await txn.query(
          table,
          columns: ['uuid'],
          where: '$column = ?',
          whereArgs: [gone['id']],
        );
        if (rows.isEmpty) continue;
        tables[table] = [for (final row in rows) row['uuid']! as Uint8List];
      }
      await _absorb(txn, store, merged, hex, tables);
    }
  }

  /// An entry was just written on [customerId] by this device (a payment
  /// taken on its page, the void of a sale that was its own, a reversal):
  /// when that customer was merged away, its balance goes on to the
  /// customer that was kept, as for a late arrival. One indexed read when
  /// it was not — which is always but for a handful of customers, and
  /// always on a counter (it holds no `merged:` key). The caller's
  /// transaction (`DebtRepository._insert`).
  ///
  /// A database from before the sync tables (schema 12 or older, as the
  /// migration tests open one) has merged nobody: the missing table is that
  /// answer, not an error.
  static Future<void> afterEntry(DatabaseExecutor db, int customerId) async {
    final List<Map<String, Object?>> rows;
    try {
      rows = await db.rawQuery(
        'SELECT s.key FROM sync_state s WHERE s.key = ? || '
        'lower(hex((SELECT c.uuid FROM customers c WHERE c.id = ?)))',
        [mergedPrefix, customerId],
      );
    } on DatabaseException catch (e) {
      if (e.isNoSuchTableError('sync_state')) return;
      rethrow;
    }
    if (rows.isEmpty) return;
    final mergedHex = (rows.first['key']! as String).substring(
      mergedPrefix.length,
    );
    final store = SyncStore(db);
    await _absorb(
      db,
      store,
      await store.readPrefix(mergedPrefix),
      mergedHex,
      const {},
    );
  }

  static Future<void> _absorb(
    DatabaseExecutor txn,
    SyncStore store,
    Map<String, Object?> merged,
    String mergedHex,
    Map<String, List<Uint8List>> tables,
  ) async {
    final keptHex = merged['$mergedPrefix$mergedHex'];
    if (keptHex is! String) return;
    final gone = await _customer(txn, uuid: SyncSchema.uuidFromText(mergedHex));
    final kept = await _customer(txn, uuid: SyncSchema.uuidFromText(keptHex));
    if (gone == null || kept == null) return;
    final mergeId = gone['id']! as int;
    final keepId = kept['id']! as int;
    // The merge's own record when it is here; else what this device moves
    // is kept apart ([rebuiltPrefix]) — an undo needs the whole record.
    var recordKey = '$recordPrefix$mergedHex';
    var text = await store.readString(recordKey);
    if (text == null) {
      recordKey = '$rebuiltPrefix$mergedHex';
      text = await store.readString(recordKey);
    }
    final record = text == null
        ? <String, Object?>{'keep': keptHex}
        : (jsonDecode(text) as Map).cast<String, Object?>();
    final moved = <String, List<Uint8List>>{};
    for (final (key, table, column) in _links) {
      for (final uuid in tables[table] ?? const <Uint8List>[]) {
        final changed = await txn.update(
          table,
          {column: keepId},
          where: 'uuid = ? AND $column = ?',
          whereArgs: [uuid, mergeId],
        );
        if (changed == 0) continue;
        (moved[table] ??= []).add(uuid);
        record[key] = [...?(record[key] as List?), _hex(uuid)];
      }
    }
    final at = ShopClock.now();
    final balance = await _moveBalance(
      txn,
      mergeId: mergeId,
      keepId: keepId,
      noteMerged: (record['note_merged'] as String?) ??
          plainNote(kept['name']! as String),
      noteKept:
          (record['note_kept'] as String?) ?? plainNote(gone['name']! as String),
      at: at,
    );
    if (balance.entries.isNotEmpty) {
      record['entries'] = [...?(record['entries'] as List?), balance.entries];
    }
    // The device still had it switched on, and said so.
    if (gone['is_active'] != 0) {
      await txn.update(
        'customers',
        {'is_active': 0},
        where: 'id = ?',
        whereArgs: [mergeId],
      );
    }
    if (moved.isEmpty && balance.entries.isEmpty) return;
    await store.write(recordKey, jsonEncode(record));
    await AuditRepository(txn).log(
      AuditAction.customerMerge,
      entityType: 'customer',
      entityId: keepId,
      details: {
        'row': mergedHex,
        'other': keptHex,
        'customer': kept['name'],
        'other_name': gone['name'],
        'late': 1,
        'amount': balance.balance == 0 ? null : balance.balance,
        'accounts': moved['customer_accounts']?.length,
        'invoices': moved['invoices']?.length,
        'cards': moved['voucher_codes']?.length,
      },
      at: at,
    );
    // The kept customer was itself merged away since: onward.
    if (merged['$mergedPrefix$keptHex'] is String) {
      await _absorb(txn, store, merged, keptHex, moved);
    }
  }

  // ---- Undo ----------------------------------------------------------------

  /// Takes the merge of customer [mergedId] back (see the class). [note] is
  /// what the reversal entries say.
  ///
  /// Throws [HubOnlyException] on a client and [CustomerMergeException]
  /// ([CustomerMergeRefusal.notMerged], [CustomerMergeRefusal.keptIsMerged]).
  Future<void> undo(int mergedId, {String? approvedBy, String? note}) async {
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      await _mainDeviceOnly(txn);
      final gone = await _customer(txn, id: mergedId);
      if (gone == null) {
        throw const CustomerMergeException(CustomerMergeRefusal.missing);
      }
      final store = SyncStore(txn);
      final mergedHex = _hex(gone['uuid']);
      final keptHex = await store.readString('$mergedPrefix$mergedHex');
      if (keptHex == null) {
        throw const CustomerMergeException(CustomerMergeRefusal.notMerged);
      }
      if (await store.read('$mergedPrefix$keptHex') != null) {
        throw const CustomerMergeException(CustomerMergeRefusal.keptIsMerged);
      }
      final record = await _record(store, mergedHex);
      if (record == null) {
        // Known here only from the audit log ([rebuild]): an undo needs
        // the merge's own record, which is on the old main device.
        throw const CustomerMergeException(CustomerMergeRefusal.notHere);
      }
      final kept = await _customer(txn, uuid: SyncSchema.uuidFromText(keptHex));
      final keepId = kept?['id'] as int?;
      final at = ShopClock.now();

      // Rows: back, when they still point at the kept customer.
      if (keepId != null) {
        await _rowsBack(txn, record, mergedId: mergedId, keepId: keepId);
        // Special prices: a copied one goes, unless it was changed since.
        final pricing = PricingRepository(txn);
        for (final price in (record['prices'] as List?) ?? const []) {
          final [product, package, minor] = price as List;
          final found = await txn.rawQuery(
            'SELECT cp.product_id, cp.package_id FROM customer_prices cp '
            'JOIN products p ON p.id = cp.product_id '
            'LEFT JOIN product_packages k ON k.id = cp.package_id '
            'WHERE cp.customer_id = ? AND p.uuid = ? AND cp.price_minor = ? '
            'AND ${package == '' ? 'cp.package_id = 0' : 'k.uuid = ?'}',
            [
              keepId,
              SyncSchema.uuidFromText('$product'),
              minor,
              if (package != '') SyncSchema.uuidFromText('$package'),
            ],
          );
          for (final row in found) {
            await pricing.setCustomerPrice(
              customerId: keepId,
              productId: row['product_id']! as int,
              packageId: row['package_id']! as int,
              priceMinor: null,
            );
          }
        }
        // What the kept customer was given, when it still has just that.
        final filled = record['filled'];
        if (filled is Map && kept != null) {
          final back = <String, Object?>{
            for (final MapEntry(:key, :value) in filled.entries)
              if (kept['$key'] == value) '$key': null,
          };
          if (back.containsKey('phone')) back['phone_norm'] = null;
          if (back.isNotEmpty) {
            await txn.update(
              'customers',
              back,
              where: 'id = ?',
              whereArgs: [keepId],
            );
          }
        }
      }

      // No longer merged — first, or the reversals below would be carried
      // on to the kept customer again (`afterEntry`).
      await store.write('$mergedPrefix$mergedHex', null);

      // The balance: every entry of every pair is cancelled by a REVERSAL —
      // once (one somebody cancelled by hand since is left as it is).
      final back = await _reverseEntries(
        txn,
        record,
        mergedId: mergedId,
        why: note ?? plainNote((kept?['name'] as String?) ?? ''),
        at: at,
      );

      final wasActive = record['was_active'] != 0;
      if (wasActive && gone['is_active'] == 0) {
        await txn.update(
          'customers',
          {'is_active': 1},
          where: 'id = ?',
          whereArgs: [mergedId],
        );
      }
      await store.write('$recordPrefix$mergedHex', null);
      await AuditRepository(txn).log(
        AuditAction.customerMergeUndo,
        entityType: 'customer',
        entityId: mergedId,
        details: {
          // (An undone merge is not rebuilt from the log — [rebuild].)
          'row': mergedHex,
          'other': keptHex,
          'customer': gone['name'],
          'other_name': kept?['name'],
          'amount': back == 0 ? null : back,
          'approved_by': approvedBy,
        },
        at: at,
      );
    });
  }

  /// The undo record of the merge of [mergedHex] — with what this device
  /// moved for it while it knew the merge only from the log, put into it
  /// for good. Null: the record is not here.
  static Future<Map<String, Object?>?> _record(
    SyncStore store,
    String mergedHex,
  ) async {
    final text = await store.readString('$recordPrefix$mergedHex');
    if (text == null) return null;
    final record = (jsonDecode(text) as Map).cast<String, Object?>();
    final extra = await store.readString('$rebuiltPrefix$mergedHex');
    if (extra == null) return record;
    final more = (jsonDecode(extra) as Map).cast<String, Object?>();
    for (final key in [for (final (key, _, _) in _links) key, 'entries']) {
      final added = more[key];
      if (added is! List || added.isEmpty) continue;
      record[key] = [...?(record[key] as List?), ...added];
    }
    await store.write('$recordPrefix$mergedHex', jsonEncode(record));
    await store.write('$rebuiltPrefix$mergedHex', null);
    return record;
  }

  /// The rows [record] moved go back to [mergedId] — those that still point
  /// at [keepId].
  static Future<void> _rowsBack(
    DatabaseExecutor txn,
    Map<String, Object?> record, {
    required int mergedId,
    required int keepId,
  }) async {
    for (final (key, table, column) in _links) {
      for (final hex in (record[key] as List?) ?? const []) {
        await txn.update(
          table,
          {column: mergedId},
          where: 'uuid = ? AND $column = ?',
          whereArgs: [SyncSchema.uuidFromText('$hex'), keepId],
        );
      }
    }
  }

  /// Every entry of every pair [record] wrote is cancelled by a REVERSAL —
  /// once. What came back to [mergedId] (base minor).
  static Future<int> _reverseEntries(
    DatabaseExecutor txn,
    Map<String, Object?> record, {
    required int mergedId,
    required String why,
    required DateTime at,
  }) async {
    var back = 0;
    for (final pair in (record['entries'] as List?) ?? const []) {
      for (final hex in pair as List) {
        final rows = await txn.rawQuery(
          'SELECT t.*, (SELECT rv.id FROM debt_transactions rv '
          'WHERE rv.reverses_id = t.id) AS reversed_by_id '
          'FROM debt_transactions t WHERE t.uuid = ?',
          [SyncSchema.uuidFromText('$hex')],
        );
        if (rows.isEmpty) continue;
        final entry = DebtEntry.fromMap(rows.first);
        if (!entry.canBeReversed) continue;
        await DebtRepository.postReversal(txn, entry, reason: why, at: at);
        if (entry.customerId == mergedId) back -= entry.signedBaseMinor;
      }
    }
    return back;
  }

  // ---- Rebuilt from the audit log ------------------------------------------

  /// A DEVICE BECAME THE MAIN DEVICE WITHOUT THE OLD ONE'S STATE (a
  /// promote; or merge lines of an old main device arrived here later, by
  /// a reconcile): the merges are read from the audit log —
  /// [AuditAction.customerMerge] / [AuditAction.customerMergeUndo] lines,
  /// which travel and carry both customers' uuids — in order. Every merge
  /// that was not undone gets its `merged:` key back (an undo record is
  /// NOT made up: the merge is undone once the old main device's record
  /// has come — [undo] refuses with [CustomerMergeRefusal.notHere] till
  /// then); one this device marked from the log and that the log now says
  /// was undone is taken out again, with what this device moved for it.
  /// Then [sweep]. A key this device has is never overwritten.
  static Future<void> rebuild(DatabaseExecutor txn) async {
    final lines = await txn.rawQuery(
      'SELECT action, details FROM audit_log WHERE action IN (?, ?) '
      'ORDER BY created_at ASC, id ASC',
      [AuditAction.customerMerge.db, AuditAction.customerMergeUndo.db],
    );
    // merged customer (hex) → kept customer (hex), or null: undone.
    final state = <String, String?>{};
    for (final line in lines) {
      final text = line['details'] as String?;
      if (text == null) continue;
      final details = jsonDecode(text) as Map;
      final row = details['row'];
      final other = details['other'];
      if (row is! String) continue;
      state[row] = line['action'] == AuditAction.customerMerge.db &&
              other is String
          ? other
          : null;
    }
    if (state.isEmpty) return;
    final store = SyncStore(txn);
    for (final MapEntry(key: hex, value: keep) in state.entries) {
      final had = await store.readString('$mergedPrefix$hex');
      if (keep != null) {
        if (had == null) await store.write('$mergedPrefix$hex', keep);
      } else if (had != null &&
          await store.read('$recordPrefix$hex') == null) {
        await _retract(txn, store, hex, had);
      }
    }
    await sweep(txn);
  }

  /// A merge this device knew only from the log was undone (on the old
  /// main device): what THIS device moved for it goes back, its pairs are
  /// cancelled, and it is no longer merged here.
  static Future<void> _retract(
    DatabaseExecutor txn,
    SyncStore store,
    String mergedHex,
    String keptHex,
  ) async {
    await store.write('$mergedPrefix$mergedHex', null);
    final text = await store.readString('$rebuiltPrefix$mergedHex');
    await store.write('$rebuiltPrefix$mergedHex', null);
    if (text == null) return;
    final record = (jsonDecode(text) as Map).cast<String, Object?>();
    final gone = await _customer(txn, uuid: SyncSchema.uuidFromText(mergedHex));
    final kept = await _customer(txn, uuid: SyncSchema.uuidFromText(keptHex));
    if (gone == null) return;
    final mergedId = gone['id']! as int;
    if (kept != null) {
      await _rowsBack(
        txn,
        record,
        mergedId: mergedId,
        keepId: kept['id']! as int,
      );
    }
    await _reverseEntries(
      txn,
      record,
      mergedId: mergedId,
      why: plainNote((kept?['name'] as String?) ?? ''),
      at: ShopClock.now(),
    );
  }

  // ---- Reading -------------------------------------------------------------

  /// What the page of customer [customerId] says about merges: whom it was
  /// merged into, and who was merged into it. Empty on a device that is
  /// not where merges are made (a client holds no record of them).
  Future<CustomerMergeInfo> infoOf(int customerId) async {
    final store = SyncStore(_db);
    final merged = await store.readPrefix(mergedPrefix);
    if (merged.isEmpty) return const CustomerMergeInfo();
    final self = await _customer(_db, id: customerId);
    if (self == null) return const CustomerMergeInfo();
    final hex = _hex(self['uuid']);
    MergedCustomer? into;
    final absorbed = <(MergedCustomer, int)>[];
    for (final MapEntry(:key, :value) in merged.entries) {
      final other = key.substring(mergedPrefix.length);
      if (other == hex && value is String) {
        final kept = await _customer(_db, uuid: SyncSchema.uuidFromText(value));
        if (kept != null) {
          into = (
            id: kept['id']! as int,
            name: kept['name']! as String,
            // (Known from the log only: undone once the record is here.)
            undoable: await store.read('$recordPrefix$other') != null,
          );
        }
      } else if (value == hex) {
        final gone = await _customer(_db, uuid: SyncSchema.uuidFromText(other));
        if (gone == null) continue;
        final text = await store.readString('$recordPrefix$other');
        final at = text == null
            ? 0
            : ((jsonDecode(text) as Map)['at'] as int?) ?? 0;
        absorbed.add((
          (
            id: gone['id']! as int,
            name: gone['name']! as String,
            undoable: text != null,
          ),
          at,
        ));
      }
    }
    absorbed.sort((a, b) => b.$2.compareTo(a.$2));
    return CustomerMergeInfo(
      mergedInto: into,
      absorbed: [for (final (one, _) in absorbed) one],
    );
  }
}
