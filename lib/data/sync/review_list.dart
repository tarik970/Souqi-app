import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../domain/models/hub_only.dart';
import '../../domain/models/purchase.dart' show PurchaseException;
import '../../domain/models/voucher.dart';
import '../db/sync_schema.dart';
import '../repositories/audit_repository.dart';
import '../repositories/average_costs.dart';
import '../repositories/customer_merge_repository.dart';
import '../repositories/supplier_merge_repository.dart';
import '../repositories/debt_repository.dart';
import '../repositories/document_prefix_repository.dart';
import '../repositories/purchase_repository.dart';
import 'code_leases.dart';
import 'product_revival.dart';
import 'purchase_rest.dart';
import 'sync_spec.dart';
import 'sync_store.dart';

/// What "restore" did.
enum ReviewRestore {
  /// Done: the other value is back (and travels to every device).
  done,

  /// The row the line is about is not there any more.
  gone,

  /// The database refused (the value is taken by yet another row…).
  refused,

  /// This line has nothing to put back.
  notPossible,
}

/// THE OWNER'S REVIEW LIST ON THE MAIN DEVICE (app 1.4.2,
/// docs/sync-design.md §6.6): everything the merge decided on its own that
/// the owner may want to look at.
///
/// NOTHING NEW IS STORED ABOUT WHAT HAPPENED: every item IS a line of the
/// audit log — the one the merge wrote when it decided (`SyncReceiver`), or
/// the one a device wrote and sent up (an extension of "stop selling", a
/// conflict it settled itself). The list only remembers WHICH lines the
/// owner has not answered: one key per line in the Hub's own `sync_state`
/// (`rev:<id of the line>`). An answer removes the key and writes its own
/// line ([AuditAction.reviewDecision]) — the history stays in the log.
///
/// KEEP = "seen, leave it as the merge decided". RESTORE = put back what
/// lost — an ordinary change made on the main device, which travels to
/// every device like any other. Not every kind has something to restore
/// ([canRestore]).
class ReviewList {
  ReviewList(this._db);

  final Database _db;

  static const String prefix = 'rev:';

  /// The lines the list shows.
  static const Set<AuditAction> kinds = {
    AuditAction.syncConflict,
    AuditAction.syncDuplicate,
    AuditAction.syncOverLimit,
    AuditAction.syncProductKept,
    AuditAction.syncSoldDeleted,
    AuditAction.hubAbsenceExtend,
    AuditAction.codeLeaseFrozen,
    AuditAction.codeSoldTwice,
    // App 1.4.3.
    AuditAction.syncHandedIn,
    AuditAction.syncCustomerTwin,
    AuditAction.syncDoubleRenewal,
    AuditAction.syncLateSale,
    // App 1.4.4.
    AuditAction.syncDeleteKept,
    // App 1.4.6.
    AuditAction.syncOverpaid,
    // App 2.0.0.
    AuditAction.syncOversold,
    AuditAction.syncCountAgain,
    // App 2.0.1.
    AuditAction.syncSameDelivery,
    AuditAction.syncSameSupplier,
    // App 2.0.2.
    AuditAction.syncTransferTwice,
    AuditAction.syncTransferExtra,
    AuditAction.syncLateCount,
  };

  static final Set<String> _kindNames = {for (final kind in kinds) kind.db};

  static bool isKind(Object? action) => _kindNames.contains(action);

  static String _key(int line) => '$prefix${line.toString().padLeft(12, '0')}';

  /// Puts the audit line [line] on the list — on the main device only.
  static Future<void> open(DatabaseExecutor db, int line) async {
    final role = await db.query(
      'local_state',
      columns: ['role'],
      where: 'id = 1',
      limit: 1,
    );
    if (role.isEmpty || role.first['role'] != 'H') return;
    await SyncStore(db).write(_key(line), 1);
  }

  /// Whether a line of this kind about the product [productId] still waits
  /// for an answer.
  static Future<bool> waitsFor(
    DatabaseExecutor db,
    AuditAction action,
    int productId,
  ) async =>
      (await db.rawQuery(
        'SELECT 1 FROM audit_log a WHERE a.product_id = ? AND a.action = ? '
        "AND EXISTS (SELECT 1 FROM sync_state s WHERE s.key = '$prefix' "
        "|| substr('000000000000' || a.id, -12)) LIMIT 1",
        [productId, action.db],
      ))
          .isNotEmpty;

  /// Whether a line of this kind whose details contain [needle] (a uuid in
  /// hex: what it is about) still waits for an answer.
  static Future<bool> waitsForDetail(
    DatabaseExecutor db,
    AuditAction action,
    String needle,
  ) async =>
      (await db.rawQuery(
        'SELECT 1 FROM audit_log a WHERE a.action = ? AND a.details LIKE ? '
        "AND EXISTS (SELECT 1 FROM sync_state s WHERE s.key = '$prefix' "
        "|| substr('000000000000' || a.id, -12)) LIMIT 1",
        [action.db, '%$needle%'],
      ))
          .isNotEmpty;

  /// How many lines wait for the owner (the badge).
  Future<int> count() => SyncStore(_db).countPrefix(prefix);

  /// The lines that wait, newest first. A line that is gone from the log
  /// (deleted with its day) is taken off the list here.
  Future<List<AuditEntry>> items() async {
    // Sales of a deleted product that is there again are linked, and are
    // nothing to answer any more (app 1.4.3).
    await ProductRevival.sweep(_db);
    final keys = await SyncStore(_db).readPrefix(prefix);
    final ids = [
      for (final key in keys.keys)
        if (int.tryParse(key.substring(prefix.length)) case final int id) id,
    ];
    final lines = await AuditRepository(_db).byIds(ids);
    final found = {for (final line in lines) line.id};
    for (final id in ids) {
      if (!found.contains(id)) await SyncStore(_db).write(_key(id), null);
    }
    if (lines.isEmpty) return const [];
    // WHICH DEVICE: the line says so when the main device wrote it about
    // another device's work; a line a device wrote itself is that device's
    // (its stamp).
    final names = <int, String>{
      for (final row in await _db.query('devices', columns: ['device_no', 'name']))
        row['device_no']! as int: (row['name'] as String?) ?? '',
    };
    final stamps = <int, int?>{};
    for (var i = 0; i < lines.length; i += 400) {
      final part = lines.sublist(
        i,
        i + 400 > lines.length ? lines.length : i + 400,
      );
      for (final row in await _db.rawQuery(
        'SELECT id, device_id FROM audit_log '
        'WHERE id IN (${List.filled(part.length, '?').join(', ')})',
        [for (final line in part) line.id],
      )) {
        stamps[row['id']! as int] = int.tryParse('${row['device_id']}');
      }
    }
    final prefixes = DocumentPrefixRepository(_db);
    final out = <AuditEntry>[];
    for (final line in lines.reversed) {
      final stamp = stamps[line.id];
      final other = line.details['other_invoice_no'];
      final extra = <String, Object?>{
        if (line.details['device'] is! int && stamp != null) ...{
          'device': stamp,
          if ((names[stamp] ?? '').isNotEmpty) 'device_name': names[stamp],
        },
        // The second invoice of a card that was sold twice, as it is read.
        if (other is int)
          'other_invoice_prefix':
              await prefixes.of(DocumentKind.invoice, other),
        // The returns that went with an invoice deleted on a replaced old
        // main device (app 1.4.4), as they are read.
        if (line.details['returns'] case final List returns)
          'return_prefixes': [
            for (final lost in returns)
              lost is Map && lost['return_no'] is int
                  ? await prefixes.of(
                      DocumentKind.saleReturn,
                      lost['return_no'] as int,
                    )
                  : null,
          ],
        ...await _moneyOf(line),
      };
      out.add(
        extra.isEmpty
            ? line
            : AuditEntry(
                id: line.id,
                createdAt: line.createdAt,
                action: line.action,
                productId: line.productId,
                productName: line.productName,
                userId: line.userId,
                userName: line.userName,
                documentPrefixes: line.documentPrefixes,
                details: {...line.details, ...extra},
              ),
      );
    }
    return out;
  }

  /// A product's price or cost that lost: the currency it is in, so that a
  /// screen can write the amount (`price_currency`, `cost_currency`).
  Future<Map<String, Object?>> _moneyOf(AuditEntry line) async {
    final lost = line.details['lost'];
    final row = line.details['row'];
    if (line.action != AuditAction.syncConflict.db ||
        line.details['table'] != 'products' ||
        lost is! Map ||
        row is! String ||
        !(lost.containsKey('price_minor') || lost.containsKey('cost_minor'))) {
      return const {};
    }
    final rows = await _db.query(
      'products',
      columns: ['currency_code', 'cost_currency_code'],
      where: 'uuid = ?',
      whereArgs: [SyncSchema.uuidFromText(row)],
      limit: 1,
    );
    if (rows.isEmpty) return const {};
    return {
      'price_currency': lost['currency_code'] ?? rows.first['currency_code'],
      'cost_currency':
          lost['cost_currency_code'] ?? rows.first['cost_currency_code'],
    };
  }

  /// The line that asks about the codes frozen with device [deviceNo], when
  /// the owner has not answered it yet.
  Future<AuditEntry?> frozenQuestion(int deviceNo) async {
    for (final line in await items()) {
      if (line.action == AuditAction.codeLeaseFrozen.db &&
          line.details['device'] == deviceNo) {
        return line;
      }
    }
    return null;
  }

  /// Whether [line] has something to put back.
  static bool canRestore(AuditEntry line) {
    final details = line.details;
    return switch (AuditAction.fromDb(line.action)) {
      AuditAction.syncConflict =>
        details['row'] is String && details['lost'] is Map,
      AuditAction.syncDuplicate => details['row'] is String &&
          details['column'] is String &&
          details['value'] != null,
      AuditAction.syncProductKept => line.productId != null,
      // "Bring it back": the deleted product is made again (or found) and
      // its sales are linked to it (app 1.4.3, `ProductRevival`).
      AuditAction.syncSoldDeleted => details['row'] is String,
      AuditAction.codeLeaseFrozen => details['device'] is int,
      // "They are one": the newcomer is merged into the one that was here.
      AuditAction.syncCustomerTwin =>
        details['row'] is String && details['other'] is String,
      // "Delete it": the invoice a replaced old main device deleted while
      // it was away goes here too (app 1.4.4) — the screen asks the
      // permission to delete invoices first.
      AuditAction.syncDeleteKept => details['row'] is String,
      // "Refund it" (app 1.4.6): what the payment was too much is given back.
      AuditAction.syncOverpaid =>
        details['payment'] is String && details['amount'] is int,
      // "It is one delivery": the newcomer is voided. "It is one supplier":
      // the newcomer is merged into the one that was here (app 2.0.5).
      AuditAction.syncSameDelivery => details['row'] is String,
      AuditAction.syncSameSupplier =>
        details['row'] is String && details['other'] is String,
      _ => false,
    };
  }

  /// THE OWNER'S ANSWER "leave it": the line leaves the list.
  Future<void> keep(AuditEntry line, {String? approvedBy}) async {
    if (AuditAction.fromDb(line.action) == AuditAction.codeLeaseFrozen) {
      // "They stay frozen" is a decision about cards: it has its own line.
      final device = line.details['device'];
      if (device is int) {
        await CodeLeases(_db).keepFrozen(device, approvedBy: approvedBy);
      }
    }
    await _db.transaction(
      (txn) => _decided(txn, line, 'keep', approvedBy: approvedBy),
    );
  }

  /// THE OWNER'S ANSWER "put it back". Throws nothing: the result says
  /// what happened, and the line leaves the list only when it is [done] or
  /// the row is [gone].
  ///
  /// [mergeNotes]: what the two ledger entries of a customer merge say
  /// (the screen words them; `CustomerMergeRepository.merge`). [refundNote]:
  /// what the ledger entries of a refund say; [voidNote]: why a purchase is
  /// voided.
  Future<ReviewRestore> restore(
    AuditEntry line, {
    String? approvedBy,
    ({String merged, String kept})? mergeNotes,
    String refundNote = 'refund',
    String voidNote = 'same delivery',
  }) async {
    if (!canRestore(line)) return ReviewRestore.notPossible;
    final action = AuditAction.fromDb(line.action);
    if (action == AuditAction.codeLeaseFrozen) {
      // The frozen codes are the main device's again.
      await CodeLeases(_db).releaseFrozen(
        line.details['device']! as int,
        approvedBy: approvedBy,
      );
      await _db.transaction((txn) => _decided(txn, line, 'restore'));
      return ReviewRestore.done;
    }
    try {
      return await _db.transaction((txn) async {
        final result = switch (action) {
          AuditAction.syncConflict => await _restoreValues(txn, line),
          AuditAction.syncDuplicate => await _restoreUnique(txn, line),
          AuditAction.syncProductKept => await _switchOn(txn, line),
          AuditAction.syncSoldDeleted => await ProductRevival.bringBack(
              txn,
              line,
              approvedBy: approvedBy,
            ),
          AuditAction.syncCustomerTwin => await _mergeTwins(
              txn,
              line,
              approvedBy: approvedBy,
              notes: mergeNotes,
            ),
          AuditAction.syncDeleteKept => await _deleteKept(txn, line),
          // (0 = it was reversed, or the credit has been used since.)
          AuditAction.syncOverpaid => await DebtRepository.refundPayment(
                txn,
                uuidHex: line.details['payment']! as String,
                amountBaseMinor: line.details['amount']! as int,
                reason: refundNote,
                approvedBy: approvedBy,
              ) >
                  0
              ? ReviewRestore.done
              : ReviewRestore.gone,
          AuditAction.syncSameDelivery => await _voidDelivery(
              txn,
              line,
              reason: voidNote,
              approvedBy: approvedBy,
            ),
          AuditAction.syncSameSupplier => await _mergeSuppliers(
              txn,
              line,
              approvedBy: approvedBy,
              notes: mergeNotes,
            ),
          _ => ReviewRestore.notPossible,
        };
        if (result == ReviewRestore.done || result == ReviewRestore.gone) {
          await _decided(
            txn,
            line,
            result == ReviewRestore.done ? 'restore' : 'gone',
            approvedBy: approvedBy,
          );
        }
        return result;
      });
    } on DatabaseException {
      return ReviewRestore.refused;
    } on HubOnlyException {
      // A device is correcting that very payment right now.
      return ReviewRestore.refused;
    } on PurchaseException {
      // Goods of it went back to the supplier already — or not all of it has
      // arrived here yet ([waitingFor]).
      return ReviewRestore.refused;
    }
  }

  /// Why "it is one delivery" was refused ([restore]), when not all of that
  /// purchase has arrived yet: the device the rest comes from (app 2.0.3).
  Future<String?> waitingFor(AuditEntry line) async {
    if (line.action != AuditAction.syncSameDelivery.db) return null;
    final row = await _row(_db, 'purchases', line.details['row']);
    return row == null
        ? null
        : PurchaseRest.waitingFor(_db, row['id']! as int);
  }

  static Future<ReviewRestore> _voidDelivery(
    Transaction txn,
    AuditEntry line, {
    required String reason,
    String? approvedBy,
  }) async {
    final row = await _row(txn, 'purchases', line.details['row']);
    if (row == null || row['voided_at'] != null) return ReviewRestore.gone;
    await PurchaseRepository.voidIn(
      txn,
      row['id']! as int,
      reason: reason,
      approvedBy: approvedBy,
    );
    return ReviewRestore.done;
  }

  /// Two suppliers that are one (app 2.0.5): the newcomer is merged into the
  /// one that was here, or into whoever THAT one was merged into since.
  static Future<ReviewRestore> _mergeSuppliers(
    Transaction txn,
    AuditEntry line, {
    String? approvedBy,
    ({String merged, String kept})? notes,
  }) async {
    final merge = await _row(txn, 'suppliers', line.details['row']);
    final keep = await _row(
      txn,
      'suppliers',
      await SupplierMergeRepository.keptOf(txn, line.details['other']),
    );
    if (keep == null || merge == null) return ReviewRestore.gone;
    try {
      await SupplierMergeRepository.mergeIn(
        txn,
        keepId: keep['id']! as int,
        mergeId: merge['id']! as int,
        approvedBy: approvedBy,
        noteMerged: notes?.merged,
        noteKept: notes?.kept,
      );
    } on SupplierMergeException {
      // (Refused before anything was written.)
      return ReviewRestore.gone;
    }
    return ReviewRestore.done;
  }

  /// Two customers that are one (app 1.4.3): the newcomer is merged into
  /// the one that was here — or into whoever THAT one was merged into
  /// since. [ReviewRestore.gone] when one of them is not there any more or
  /// they are one already.
  static Future<ReviewRestore> _mergeTwins(
    Transaction txn,
    AuditEntry line, {
    String? approvedBy,
    ({String merged, String kept})? notes,
  }) async {
    final merge = await _row(txn, 'customers', line.details['row']);
    final keep = await _row(
      txn,
      'customers',
      await CustomerMergeRepository.keptOf(txn, line.details['other']),
    );
    if (keep == null || merge == null) return ReviewRestore.gone;
    try {
      await CustomerMergeRepository.mergeIn(
        txn,
        keepId: keep['id']! as int,
        mergeId: merge['id']! as int,
        approvedBy: approvedBy,
        noteMerged: notes?.merged,
        noteKept: notes?.kept,
      );
    } on CustomerMergeException {
      // (Refused before anything was written.)
      return ReviewRestore.gone;
    }
    return ReviewRestore.done;
  }

  static Future<void> _decided(
    Transaction txn,
    AuditEntry line,
    String decision, {
    String? approvedBy,
  }) async {
    await SyncStore(txn).write(_key(line.id), null);
    await AuditRepository(txn).log(
      AuditAction.reviewDecision,
      productId: line.productId,
      productName: line.productName,
      entityType: 'review',
      details: {
        'about': line.action,
        'decision': decision,
        'line': line.id,
        'device': line.details['device'],
        'device_name': line.details['device_name'],
        'label': line.details['label'] ?? line.details['customer'],
        'names': line.details['names'],
        'approved_by': approvedBy,
      },
    );
  }

  static Future<Set<String>> _columns(Transaction txn, String table) async => {
        for (final row in await txn.rawQuery('PRAGMA table_info("$table")'))
          row['name']! as String,
      };

  static Future<Map<String, Object?>?> _row(
    DatabaseExecutor txn,
    String table,
    Object? uuidHex,
  ) async {
    final uuid = SyncSchema.uuidFromText(uuidHex as String?);
    if (uuid == null || !SyncSchema.tables.contains(table)) return null;
    final rows = await txn.rawQuery(
      'SELECT rowid AS "@rowid", * FROM "$table" WHERE uuid = ? LIMIT 1',
      [uuid],
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// A conflict: every value that lost is written back.
  static Future<ReviewRestore> _restoreValues(
    Transaction txn,
    AuditEntry line,
  ) async {
    final table = line.details['table'];
    if (table is! String) return ReviewRestore.notPossible;
    final row = await _row(txn, table, line.details['row']);
    if (row == null) return ReviewRestore.gone;
    final columns = await _columns(txn, table);
    final links = SyncSpec.referencesOf(table);
    final here = line.details['here'] == 1;
    final values = <String, Object?>{};
    for (final MapEntry(:key, :value)
        in (line.details['lost']! as Map).entries) {
      final column = '$key';
      if (!columns.contains(column) ||
          SyncSchema.bookkeepingColumns.contains(column) ||
          column == 'id' ||
          column == 'uuid') {
        continue;
      }
      // A link written down on another device is that device's own row id:
      // it means nothing here.
      if (here && links.containsKey(column)) continue;
      if (row[column] is Uint8List) continue;
      values[column] = value;
    }
    if (values.isEmpty) return ReviewRestore.notPossible;
    await txn.update(
      table,
      values,
      where: 'rowid = ?',
      whereArgs: [row['@rowid']],
    );
    // The cost a product was given is what its average starts from, and the
    // shop's switches say whether there are averages at all (app 2.0.1).
    if (table == 'products' &&
        (values.containsKey('cost_minor') ||
            values.containsKey('cost_currency_code'))) {
      await AverageCosts.ownCostChanged(txn, row['id']);
      await AverageCosts.refresh(txn);
    } else if (table == 'settings' &&
        AverageCosts.settings.contains(row['key'])) {
      await AverageCosts.forgetAll(txn);
      await AverageCosts.refresh(txn);
    }
    return ReviewRestore.done;
  }

  /// A value two rows wanted (a barcode): the row that went without takes
  /// it, the row that holds it lets go.
  static Future<ReviewRestore> _restoreUnique(
    Transaction txn,
    AuditEntry line,
  ) async {
    final table = line.details['table'];
    final column = line.details['column'];
    final value = line.details['value'];
    if (table is! String || column is! String) return ReviewRestore.notPossible;
    final row = await _row(txn, table, line.details['row']);
    if (row == null) return ReviewRestore.gone;
    if (!(await _columns(txn, table)).contains(column)) {
      return ReviewRestore.notPossible;
    }
    await txn.rawUpdate(
      'UPDATE "$table" SET "$column" = NULL '
      'WHERE "$column" = ? AND rowid != ?',
      [value, row['@rowid']],
    );
    await txn.update(
      table,
      {column: value},
      where: 'rowid = ?',
      whereArgs: [row['@rowid']],
    );
    return ReviewRestore.done;
  }

  /// AN INVOICE DELETED ON A REPLACED OLD MAIN DEVICE IS DELETED HERE TOO
  /// (app 1.4.4) — as the archive screen deletes one
  /// (`ArchiveRepository.deleteInvoice`): its items and returns go with
  /// it, ledger entries stay without the link. An ordinary change of the
  /// main device: it reaches every device.
  static Future<ReviewRestore> _deleteKept(
    Transaction txn,
    AuditEntry line,
  ) async {
    final row = await _row(txn, 'invoices', line.details['row']);
    if (row == null) return ReviewRestore.gone;
    await txn.delete('invoices', where: 'rowid = ?', whereArgs: [row['@rowid']]);
    return ReviewRestore.done;
  }

  /// A product that was switched off instead of deleted is on sale again.
  static Future<ReviewRestore> _switchOn(
    Transaction txn,
    AuditEntry line,
  ) async {
    final changed = await txn.update(
      'products',
      {'is_active': 1},
      where: 'id = ?',
      whereArgs: [line.productId],
    );
    return changed == 0 ? ReviewRestore.gone : ReviewRestore.done;
  }
}
