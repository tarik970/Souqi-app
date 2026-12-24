import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/licensing/license_status.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/supplier.dart';
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../sync/sync_spec.dart';
import '../sync/sync_store.dart';
import 'audit_repository.dart';
import 'currency_book.dart';
import 'supplier_repository.dart';
import 'sync_repository.dart';

/// Why two suppliers are not merged, or a merge is not taken back (as
/// `CustomerMergeRefusal`).
enum SupplierMergeRefusal {
  same,
  missing,

  /// The built-in "cash purchase" is nobody's account.
  cash,

  /// The supplier to merge away was merged already.
  alreadyMerged,

  /// The supplier to keep was itself merged into another one.
  keptIsMerged,

  /// Nothing to take back.
  notMerged,

  /// This main device knows the merge only from the log: it is undone once
  /// the old main device has handed its record over.
  notHere,
}

class SupplierMergeException implements Exception {
  const SupplierMergeException(this.reason);

  final SupplierMergeRefusal reason;

  @override
  String toString() => 'SupplierMergeException(${reason.name})';
}

/// One side of a merge on a supplier's page.
typedef MergedSupplier = ({int id, String name, bool undoable});

/// What the page of one supplier says about merges.
class SupplierMergeInfo {
  const SupplierMergeInfo({this.mergedInto, this.absorbed = const []});

  final MergedSupplier? mergedInto;

  /// The suppliers that were merged INTO this one, newest merge first.
  final List<MergedSupplier> absorbed;

  bool get isEmpty => mergedInto == null && absorbed.isEmpty;
}

/// TWO SUPPLIERS THAT ARE ONE BECOME ONE (app 2.0.5) — by the rules of two
/// customers (`CustomerMergeRepository`, where every rule is explained), on
/// the main device or a device on its own, in ONE transaction:
///
/// - the merged supplier's PURCHASES, its ORDERS (app 2.0.6), the GOODS
///   SENT BACK to it and the PRODUCTS bought from it go to the supplier that is kept (what a paper
///   printed — the name — never changes);
/// - ITS BALANCE, CURRENCY BY CURRENCY, by ledger entries of type
///   ADJUSTMENT: one brings the merged account to zero, and on the kept one
///   there is one for every purchase that was not paid in full yet, with
///   its number and the day it is due — "to pay" says the same after as
///   before. A LEDGER ROW IS NEVER POINTED AT ANOTHER SUPPLIER: payments
///   and purchases stay readable on the account they were written on;
/// - the kept supplier's empty phone, address, notes and delivery days are
///   filled in, the merged one is switched off.
///
/// LATE ARRIVALS ([absorbLate], [afterEntry]): what a device that was apart
/// still wrote on the merged supplier — or this one, by voiding an old
/// purchase — goes on to the kept one. UNDO ([undo]) puts back exactly what
/// was moved; what happened on the kept account since stays there.
class SupplierMergeRepository {
  SupplierMergeRepository(this._db, {this.guard});

  final Database _db;

  /// The licence, asked before entries are written.
  final LicenseGuard? guard;

  /// MAIN DEVICE: `smerged:<uuid of the merged supplier>` → the uuid (hex)
  /// of the one it was merged into.
  static const String mergedPrefix = 'smerged:';

  /// MAIN DEVICE: `smerge:<uuid>` → what the merge moved, as JSON ([undo]).
  static const String recordPrefix = 'smerge:';

  /// MAIN DEVICE: `smergeb:<uuid>` → what THIS device moved for a merge it
  /// knows only from the log ([rebuild]).
  static const String rebuiltPrefix = 'smergeb:';

  static const List<(String, String)> _links = [
    ('products', 'products'),
    ('purchases', 'purchases'),
    ('returns', 'purchase_returns'),
    ('orders', 'purchase_orders'),
  ];

  static const List<String> _facts = [
    'phone',
    'address',
    'notes',
    'delivery_days',
  ];

  static String plainNote(String otherName) => '⇄ «$otherName»';

  static String _hex(Object? uuid) => SyncSchema.uuidText(uuid);

  static Future<void> _mainDeviceOnly(DatabaseExecutor db) async {
    if (await SyncRepository(db).role() == DeviceRole.client) {
      throw const HubOnlyException();
    }
  }

  static Future<Map<String, Object?>?> _supplier(
    DatabaseExecutor db, {
    int? id,
    String? hex,
  }) async {
    final rows = await db.query(
      'suppliers',
      where: id != null ? 'id = ?' : 'uuid = ?',
      whereArgs: [id ?? SyncSchema.uuidFromText(hex!)],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// The supplier (uuid, hex) that stands for [uuidHex] today: itself, or
  /// the one it was merged into — and so on.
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

  /// MAIN DEVICE: whether the supplier [uuid] was merged into another one.
  static Future<bool> isMergedAway(DatabaseExecutor db, Object? uuid) async =>
      await SyncStore(db).read('$mergedPrefix${_hex(uuid)}') != null;

  /// Merges supplier [mergeId] into [keepId]. [noteMerged] / [noteKept]: what
  /// the entries of the two accounts say (a screen words them).
  ///
  /// Throws [HubOnlyException] on a client and [SupplierMergeException].
  Future<void> merge({
    required int keepId,
    required int mergeId,
    String? approvedBy,
    String? noteMerged,
    String? noteKept,
  }) async {
    await guard?.ensureCanRecordDebt();
    await _db.transaction(
      (txn) => mergeIn(
        txn,
        keepId: keepId,
        mergeId: mergeId,
        approvedBy: approvedBy,
        noteMerged: noteMerged,
        noteKept: noteKept,
      ),
    );
  }

  /// [merge] inside the caller's transaction (the owner's review list).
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
      throw const SupplierMergeException(SupplierMergeRefusal.same);
    }
    final kept = await _supplier(txn, id: keepId);
    final merged = await _supplier(txn, id: mergeId);
    if (kept == null || merged == null) {
      throw const SupplierMergeException(SupplierMergeRefusal.missing);
    }
    if (kept['is_cash'] == 1 || merged['is_cash'] == 1) {
      throw const SupplierMergeException(SupplierMergeRefusal.cash);
    }
    final store = SyncStore(txn);
    final mergedHex = _hex(merged['uuid']);
    final keptHex = _hex(kept['uuid']);
    if (await store.read('$mergedPrefix$mergedHex') != null) {
      throw const SupplierMergeException(SupplierMergeRefusal.alreadyMerged);
    }
    if (await store.read('$mergedPrefix$keptHex') != null) {
      throw const SupplierMergeException(SupplierMergeRefusal.keptIsMerged);
    }
    final at = ShopClock.now();
    final record = <String, Object?>{
      'keep': keptHex,
      'at': at.toUtc().millisecondsSinceEpoch,
      'was_active': merged['is_active'],
      'note_merged': ?noteMerged,
      'note_kept': ?noteKept,
    };

    for (final (key, table) in _links) {
      final rows = await txn.query(
        table,
        columns: ['uuid'],
        where: 'supplier_id = ?',
        whereArgs: [mergeId],
      );
      if (rows.isEmpty) continue;
      await txn.update(
        table,
        {'supplier_id': keepId},
        where: 'supplier_id = ?',
        whereArgs: [mergeId],
      );
      record[key] = [for (final row in rows) _hex(row['uuid'])];
    }

    final moved = await _moveBalances(
      txn,
      mergeId: mergeId,
      keepId: keepId,
      noteMerged: noteMerged ?? plainNote(kept['name']! as String),
      noteKept: noteKept ?? plainNote(merged['name']! as String),
      at: at,
    );
    if (moved.entries.isNotEmpty) record['entries'] = [moved.entries];

    bool empty(Object? value) => value == null || '$value'.trim().isEmpty;
    final filled = {
      for (final column in _facts)
        if (empty(kept[column]) && !empty(merged[column]))
          column: merged[column],
    };
    if (filled.isNotEmpty) {
      await txn.update(
        'suppliers',
        {
          ...filled,
          if (filled.containsKey('phone')) 'phone_norm': merged['phone_norm'],
        },
        where: 'id = ?',
        whereArgs: [keepId],
      );
      record['filled'] = filled;
    }
    await _switch(txn, merged, on: false);
    await store.write('$mergedPrefix$mergedHex', keptHex);
    await store.write('$recordPrefix$mergedHex', jsonEncode(record));
    await AuditRepository(txn).log(
      AuditAction.supplierMerge,
      entityType: 'supplier',
      entityId: keepId,
      details: {
        // (The two uuids: [rebuild].)
        'row': mergedHex,
        'other': keptHex,
        'supplier': kept['name'],
        'other_name': merged['name'],
        'moved': moved.balances.isEmpty ? null : moved.balances,
        'purchases': (record['purchases'] as List?)?.length,
        'approved_by': approvedBy,
      },
      at: at,
    );
  }

  static Future<void> _switch(
    DatabaseExecutor txn,
    Map<String, Object?> supplier, {
    required bool on,
  }) async {
    if ((supplier['is_active'] != 0) == on) return;
    await txn.update(
      'suppliers',
      {'is_active': on ? 1 : 0},
      where: 'id = ?',
      whereArgs: [supplier['id']],
    );
  }

  /// Brings every balance of [mergeId] to zero and puts it on [keepId]: what
  /// moved per currency, and the uuids of the entries.
  static Future<({Map<String, int> balances, List<String> entries})>
      _moveBalances(
    DatabaseExecutor txn, {
    required int mergeId,
    required int keepId,
    required String noteMerged,
    required String noteKept,
    required DateTime at,
  }) async {
    final balances = {
      for (final row in await txn.rawQuery(
        'SELECT currency_code, SUM(amount_minor * direction) AS n '
        'FROM supplier_transactions WHERE supplier_id = ? '
        'GROUP BY currency_code HAVING n != 0 ORDER BY currency_code',
        [mergeId],
      ))
        row['currency_code']! as String: row['n']! as int,
    };
    if (balances.isEmpty) {
      return (balances: balances, entries: const <String>[]);
    }
    final book = await CurrencyBook.load(txn);
    final ids = <int>[];
    var step = 0;
    Future<void> entry(
      int supplier,
      int direction,
      int amount,
      String code,
      String note, {
      DateTime? dueAt,
      String? docNo,
    }) async {
      ids.add(
        await SupplierRepository.post(
          txn,
          book: book,
          supplierId: supplier,
          type: SupplierEntryType.adjustment,
          direction: direction,
          amountMinor: amount,
          currencyCode: code,
          // (A millisecond apart: the older debt stays the older one.)
          datedAt: at.add(Duration(milliseconds: step++)),
          dueAt: dueAt,
          docNo: docNo,
          note: note,
          forMerge: true,
        ),
      );
    }

    for (final MapEntry(key: code, value: balance) in balances.entries) {
      // (Read before the merged account is brought to zero.)
      final open = balance > 0
          ? await SupplierRepository.openDebits(txn, mergeId, code, balance)
          : const <({Map<String, Object?> row, int unpaidMinor})>[];
      await entry(
        mergeId,
        balance > 0 ? -1 : 1,
        balance.abs(),
        code,
        noteMerged,
      );
      if (balance < 0) {
        await entry(keepId, -1, -balance, code, noteKept);
        continue;
      }
      var left = balance;
      for (final (:row, :unpaidMinor) in open.reversed) {
        left -= unpaidMinor;
        await entry(
          keepId,
          1,
          unpaidMinor,
          code,
          noteKept,
          dueAt: row['due_at'] is int
              ? DateTime.fromMillisecondsSinceEpoch(
                  row['due_at']! as int,
                  isUtc: true,
                )
              : null,
          docNo: row['doc_no'] as String?,
        );
      }
      // (Refunds and cancelled credits owe more than the debits say.)
      if (left > 0) await entry(keepId, 1, left, code, noteKept);
    }
    final entries = <String>[];
    for (final id in ids) {
      entries.add(
        _hex(
          (await txn.query(
            'supplier_transactions',
            columns: ['uuid'],
            where: 'id = ?',
            whereArgs: [id],
          ))
              .first['uuid'],
        ),
      );
    }
    return (balances: balances, entries: entries);
  }

  // ---- Late arrivals -------------------------------------------------------

  /// MAIN DEVICE, after a batch of a device was applied: rows that name a
  /// supplier that was merged away go where everything else of it went.
  static Future<void> absorbLate(
    Transaction txn,
    Iterable<WireRow> rows,
  ) async {
    final store = SyncStore(txn);
    final merged = await store.readPrefix(mergedPrefix);
    if (merged.isEmpty) return;
    bool gone(String? hex) =>
        hex != null && merged['$mergedPrefix$hex'] is String;
    final late = <String, Map<String, List<Uint8List>>>{};
    for (final row in rows) {
      if (row.deleted) continue;
      if (row.table == 'suppliers') {
        if (gone(row.uuidHex)) late[row.uuidHex] ??= {};
        continue;
      }
      if (row.table != 'supplier_transactions' &&
          !_links.any((link) => link.$2 == row.table)) {
        continue;
      }
      final supplier = row.parents['supplier_id'];
      if (!gone(supplier)) continue;
      ((late[supplier!] ??= {})[row.table] ??= []).add(row.uuid);
    }
    for (final MapEntry(key: hex, value: tables) in late.entries) {
      await _absorb(txn, store, merged, hex, tables);
    }
  }

  /// The merges reached this main device after what was written on their
  /// suppliers (a hand-over, a move): every merged supplier is swept once.
  static Future<void> sweep(DatabaseExecutor txn) async {
    final store = SyncStore(txn);
    final merged = await store.readPrefix(mergedPrefix);
    for (final MapEntry(:key, :value) in merged.entries) {
      if (value is! String) continue;
      final hex = key.substring(mergedPrefix.length);
      await _record(store, hex);
      final gone = await _supplier(txn, hex: hex);
      if (gone == null) continue;
      final tables = <String, List<Uint8List>>{};
      for (final (_, table) in _links) {
        final rows = await txn.query(
          table,
          columns: ['uuid'],
          where: 'supplier_id = ?',
          whereArgs: [gone['id']],
        );
        if (rows.isEmpty) continue;
        tables[table] = [for (final row in rows) row['uuid']! as Uint8List];
      }
      await _absorb(txn, store, merged, hex, tables);
    }
  }

  /// An entry was just written on [supplierId] by this device (an old
  /// purchase voided, a payment taken back): when that supplier was merged
  /// away, its balance goes on to the kept one. One indexed read when not.
  static Future<void> afterEntry(DatabaseExecutor db, int supplierId) async {
    final rows = await db.rawQuery(
      'SELECT s.key FROM sync_state s WHERE s.key = ? || '
      'lower(hex((SELECT c.uuid FROM suppliers c WHERE c.id = ?)))',
      [mergedPrefix, supplierId],
    );
    if (rows.isEmpty) return;
    final store = SyncStore(db);
    await _absorb(
      db,
      store,
      await store.readPrefix(mergedPrefix),
      (rows.first['key']! as String).substring(mergedPrefix.length),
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
    final gone = await _supplier(txn, hex: mergedHex);
    final kept = await _supplier(txn, hex: keptHex);
    if (gone == null || kept == null) return;
    final mergeId = gone['id']! as int;
    final keepId = kept['id']! as int;
    // The merge's own record when it is here; else apart ([rebuiltPrefix]).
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
    for (final (key, table) in _links) {
      for (final uuid in tables[table] ?? const <Uint8List>[]) {
        final changed = await txn.update(
          table,
          {'supplier_id': keepId},
          where: 'uuid = ? AND supplier_id = ?',
          whereArgs: [uuid, mergeId],
        );
        if (changed == 0) continue;
        (moved[table] ??= []).add(uuid);
        record[key] = [...?(record[key] as List?), _hex(uuid)];
      }
    }
    final at = ShopClock.now();
    final balances = await _moveBalances(
      txn,
      mergeId: mergeId,
      keepId: keepId,
      noteMerged: (record['note_merged'] as String?) ??
          plainNote(kept['name']! as String),
      noteKept: (record['note_kept'] as String?) ??
          plainNote(gone['name']! as String),
      at: at,
    );
    if (balances.entries.isNotEmpty) {
      record['entries'] = [...?(record['entries'] as List?), balances.entries];
    }
    await _switch(txn, gone, on: false);
    if (moved.isEmpty && balances.entries.isEmpty) return;
    await store.write(recordKey, jsonEncode(record));
    await AuditRepository(txn).log(
      AuditAction.supplierMerge,
      entityType: 'supplier',
      entityId: keepId,
      details: {
        'row': mergedHex,
        'other': keptHex,
        'supplier': kept['name'],
        'other_name': gone['name'],
        'late': 1,
        'moved': balances.balances.isEmpty ? null : balances.balances,
        'purchases': moved['purchases']?.length,
      },
      at: at,
    );
    // The kept supplier was itself merged away since: onward.
    if (merged['$mergedPrefix$keptHex'] is String) {
      await _absorb(txn, store, merged, keptHex, moved);
    }
  }

  // ---- Undo ----------------------------------------------------------------

  /// Takes the merge of supplier [mergedId] back. [note]: what the cancelling
  /// entries say.
  Future<void> undo(int mergedId, {String? approvedBy, String? note}) async {
    await guard?.ensureCanRecordDebt();
    await _db.transaction((txn) async {
      await _mainDeviceOnly(txn);
      final gone = await _supplier(txn, id: mergedId);
      if (gone == null) {
        throw const SupplierMergeException(SupplierMergeRefusal.missing);
      }
      final store = SyncStore(txn);
      final mergedHex = _hex(gone['uuid']);
      final keptHex = await store.readString('$mergedPrefix$mergedHex');
      if (keptHex == null) {
        throw const SupplierMergeException(SupplierMergeRefusal.notMerged);
      }
      if (await store.read('$mergedPrefix$keptHex') != null) {
        throw const SupplierMergeException(SupplierMergeRefusal.keptIsMerged);
      }
      final record = await _record(store, mergedHex);
      if (record == null) {
        throw const SupplierMergeException(SupplierMergeRefusal.notHere);
      }
      final kept = await _supplier(txn, hex: keptHex);
      if (kept != null) {
        final keepId = kept['id']! as int;
        await _rowsBack(txn, record, mergedId: mergedId, keepId: keepId);
        // What the kept supplier was given, when it still has just that.
        if (record['filled'] case final Map filled) {
          final back = <String, Object?>{
            for (final MapEntry(:key, :value) in filled.entries)
              if (kept['$key'] == value) '$key': null,
          };
          if (back.containsKey('phone')) back['phone_norm'] = null;
          if (back.isNotEmpty) {
            await txn.update(
              'suppliers',
              back,
              where: 'id = ?',
              whereArgs: [keepId],
            );
          }
        }
      }
      // No longer merged — first, or what follows would be carried on to
      // the kept supplier again ([afterEntry]).
      await store.write('$mergedPrefix$mergedHex', null);
      final back = await _reverseEntries(
        txn,
        record,
        mergedId: mergedId,
        why: note ?? plainNote((kept?['name'] as String?) ?? ''),
      );
      if (record['was_active'] != 0) await _switch(txn, gone, on: true);
      await store.write('$recordPrefix$mergedHex', null);
      await AuditRepository(txn).log(
        AuditAction.supplierMergeUndo,
        entityType: 'supplier',
        entityId: mergedId,
        details: {
          'row': mergedHex,
          'other': keptHex,
          'supplier': gone['name'],
          'other_name': kept?['name'],
          'moved': back.isEmpty ? null : back,
          'approved_by': approvedBy,
        },
      );
    });
  }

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
    for (final key in [for (final (key, _) in _links) key, 'entries']) {
      final added = more[key];
      if (added is! List || added.isEmpty) continue;
      record[key] = [...?(record[key] as List?), ...added];
    }
    await store.write('$recordPrefix$mergedHex', jsonEncode(record));
    await store.write('$rebuiltPrefix$mergedHex', null);
    return record;
  }

  static Future<void> _rowsBack(
    DatabaseExecutor txn,
    Map<String, Object?> record, {
    required int mergedId,
    required int keepId,
  }) async {
    for (final (key, table) in _links) {
      for (final hex in (record[key] as List?) ?? const []) {
        await txn.update(
          table,
          {'supplier_id': mergedId},
          where: 'uuid = ? AND supplier_id = ?',
          whereArgs: [SyncSchema.uuidFromText('$hex'), keepId],
        );
      }
    }
  }

  /// Every entry [record] wrote is cancelled — once. What came back to
  /// [mergedId], per currency.
  static Future<Map<String, int>> _reverseEntries(
    DatabaseExecutor txn,
    Map<String, Object?> record, {
    required int mergedId,
    required String why,
  }) async {
    final back = <String, int>{};
    for (final set in (record['entries'] as List?) ?? const []) {
      for (final hex in set as List) {
        final rows = await txn.query(
          'supplier_transactions',
          where: 'uuid = ?',
          whereArgs: [SyncSchema.uuidFromText('$hex')],
        );
        if (rows.isEmpty) continue;
        final row = rows.first;
        // (One somebody cancelled by hand since is left as it is.)
        if (await SupplierRepository.cancel(txn, row, reason: why) == null) {
          continue;
        }
        if (row['supplier_id'] != mergedId) continue;
        final code = row['currency_code']! as String;
        back[code] = (back[code] ?? 0) -
            (row['amount_minor']! as int) * (row['direction']! as int);
      }
    }
    return back..removeWhere((_, minor) => minor == 0);
  }

  // ---- Rebuilt from the log ------------------------------------------------

  /// A DEVICE BECAME THE MAIN DEVICE WITHOUT THE OLD ONE'S STATE: the merges
  /// are read from the log, in order (`CustomerMergeRepository.rebuild`).
  static Future<void> rebuild(DatabaseExecutor txn) async {
    final lines = await txn.rawQuery(
      'SELECT action, details FROM audit_log WHERE action IN (?, ?) '
      'ORDER BY created_at ASC, id ASC',
      [AuditAction.supplierMerge.db, AuditAction.supplierMergeUndo.db],
    );
    final state = <String, String?>{};
    for (final line in lines) {
      final text = line['details'] as String?;
      if (text == null) continue;
      final details = jsonDecode(text) as Map;
      final row = details['row'];
      final other = details['other'];
      if (row is! String) continue;
      state[row] =
          line['action'] == AuditAction.supplierMerge.db && other is String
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
    final gone = await _supplier(txn, hex: mergedHex);
    final kept = await _supplier(txn, hex: keptHex);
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
    );
  }

  // ---- Reading -------------------------------------------------------------

  /// What the page of supplier [supplierId] says about merges; empty on a
  /// client (it holds no record of them).
  Future<SupplierMergeInfo> infoOf(int supplierId) async {
    final store = SyncStore(_db);
    final merged = await store.readPrefix(mergedPrefix);
    if (merged.isEmpty) return const SupplierMergeInfo();
    final self = await _supplier(_db, id: supplierId);
    if (self == null) return const SupplierMergeInfo();
    final hex = _hex(self['uuid']);
    MergedSupplier? into;
    final absorbed = <(MergedSupplier, int)>[];
    for (final MapEntry(:key, :value) in merged.entries) {
      if (value is! String) continue;
      final other = key.substring(mergedPrefix.length);
      if (other != hex && value != hex) continue;
      final text = await store.readString('$recordPrefix$other');
      final found = await _supplier(_db, hex: other == hex ? value : other);
      if (found == null) continue;
      final MergedSupplier one = (
        id: found['id']! as int,
        name: found['name']! as String,
        undoable: text != null,
      );
      if (other == hex) {
        into = one;
      } else {
        absorbed.add((
          one,
          text == null ? 0 : ((jsonDecode(text) as Map)['at'] as int?) ?? 0,
        ));
      }
    }
    absorbed.sort((a, b) => b.$2.compareTo(a.$2));
    return SupplierMergeInfo(
      mergedInto: into,
      absorbed: [for (final (one, _) in absorbed) one],
    );
  }
}
