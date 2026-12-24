import 'package:sqflite/sqflite.dart';

import '../../domain/models/voucher.dart' show AuditAction;
import '../db/sync_schema.dart';
import '../repositories/average_costs.dart';
import '../repositories/schema14_followup.dart';
import '../repositories/stock_ledger.dart';
import '../repositories/sync_repository.dart';
import 'archive_mirror.dart';
import 'sync_store.dart';

/// THE FIELD COPY (app 2.0.7, docs/inventory-design.md §16.3): what a phone
/// that leaves the shop — a distributor's — holds of the shop's books.
///
/// The owner says per device whether it is one (`devices.field_copy`, set on
/// the main device). Such a device sells, takes money, receives and counts
/// at ITS OWN PLACE like any counter; what it does not need, IT NEVER GETS:
///
/// - WHOLE TABLES ([withheldTables]): suppliers and what they are owed,
///   purchases, orders, goods sent back, recurring expenses, the average
///   costs an archived year keeps. Not a row, not the word that one was
///   deleted;
/// - COLUMNS ([withheldColumns]): what a thing cost, everywhere a cost is
///   written — the product, the sold line, the card, the movement, the
///   archived day. The key itself is not in the message;
/// - ROWS ([FieldView.where]): stock, counts, transfers and minimum levels
///   of other places, the activity log of other devices, their expenses and
///   the cash in their drawers.
///
/// What it does hold is said openly in the app: the products and their
/// selling prices, the customers and what they owe, the invoices (without
/// costs), who works in the shop, the names of the places, which shifts there
/// were.
///
/// ONE LIST, USED EVERYWHERE a row can travel: the first copy (`ShopCopy` —
/// the rows are never written into the file), the log (`SyncReader`), the
/// comparison (`ReconcileHub`), and on the phone itself, which forgets what it
/// held before it became one ([FieldPhone]) and leaves the withheld columns
/// out of what it sends (an empty cost is not a cost of nothing).
abstract final class FieldCopy {
  /// Children first (the order they are emptied in).
  static const List<String> withheldTables = [
    'supplier_transactions',
    'purchase_return_items',
    'purchase_returns',
    'purchase_items',
    'purchases',
    'purchase_order_items',
    'purchase_orders',
    'suppliers',
    'recurring_expenses',
    'archived_costs',
  ];

  /// table → the columns that do not travel. Every link into a table of
  /// [withheldTables] is among them (test/data/field_copy_test.dart).
  static const Map<String, Set<String>> withheldColumns = {
    'products': {'cost_minor', 'cost_currency_code', 'supplier_id'},
    'product_packages': {'cost_minor'},
    'invoice_items': {
      'cost_unit_minor',
      'cost_currency_code',
      'cost_rate_num',
      'cost_rate_den',
      'cost_basis',
      'cost_base_minor',
    },
    'invoice_return_items': {'cost_base_minor'},
    'voucher_batches': {
      'cost_per_card_minor',
      'cost_currency_code',
      'purchase_item_id',
    },
    'voucher_codes': {'sold_cost_base_minor'},
    'stock_movements': {
      'unit_cost_e6',
      'cost_currency_code',
      'value_base_minor',
      'purchase_item_id',
      'purchase_return_item_id',
    },
    'expenses': {'recurring_id', 'recurring_month'},
    'archived_days': {
      'covered_net_base_minor',
      'cogs_base_minor',
      'returned_net_base_minor',
      'returned_cogs_base_minor',
    },
  };

  static Set<String> columnsOf(String table) =>
      withheldColumns[table] ?? const {};

  /// The tables of which a device holds some rows only.
  static const List<String> filteredTables = [
    'stocktake_lines',
    'stocktakes',
    'stock_movements',
    'transfer_receipt_items',
    'transfer_receipts',
    'stock_transfer_items',
    'stock_transfers',
    'stock_rules',
    'archived_stock',
    'audit_log',
    'expenses',
    'shift_cash',
    'cash_movements',
  ];

  /// Of [filteredTables], those of which a row can stop being the device's: an
  /// expense that somebody else corrects is that device's from then on. The
  /// phone is told that it is gone.
  static const Set<String> leavingTables = {'expenses'};

  /// Lines of the activity log that the app itself reads on every device
  /// (`ArchiveMirror`, `TransferRepository.isUndone`): they come whoever
  /// wrote them.
  static final List<String> _engineActions = [
    AuditAction.syncLateSale.db,
    AuditAction.syncTransferTwice.db,
  ];

  /// THE LINES OF ITS OWN A FIELD PHONE DOES NOT KEEP: what was done on it
  /// about purchases, suppliers, orders and costs before it was one.
  static const String _tellsNoCostSql =
      "(a.action NOT LIKE 'PURCHASE%' AND a.action NOT LIKE 'SUPPLIER%' "
      "AND a.action NOT LIKE 'ORDER%' AND a.action NOT LIKE 'COST%' "
      "AND a.action NOT LIKE 'SYNC_SAME%' "
      "AND a.action NOT IN ('SALE_BELOW_COST', 'PRODUCT_IMPORT', "
      "'PRODUCT_IMPORT_UNDO') AND (a.details IS NULL OR ("
      "a.details NOT LIKE '%cost%' AND a.details NOT LIKE '%\"value\"%' "
      "AND a.details NOT LIKE '%supplier%')))";

  /// `local_state.ro_mask` of a field phone: what a counter may not write,
  /// and everything it does not hold.
  static int get readOnlyMask {
    var mask = SyncSchema.clientReadOnlyMask;
    for (final table in withheldTables) {
      mask |= 1 << SyncSchema.tableNo[table]!;
    }
    return mask;
  }

  /// The mask of THIS phone as a client of its shop.
  static Future<int> clientMask(DatabaseExecutor db) async =>
      await FieldPhone.isOne(db)
          ? readOnlyMask
          : SyncSchema.clientReadOnlyMask;

  /// MAIN DEVICE, `sync_state`: `view:<N>` = what device N was last given
  /// everything of ([FieldView.signature]; absent = the whole shop). When it
  /// is not what the device should have now, the two compare everything.
  static String viewKey(int deviceNo) => 'view:$deviceNo';

  static const String wholeShop = 'full';

  static Future<String> given(DatabaseExecutor db, int deviceNo) async =>
      await SyncStore(db).readString(viewKey(deviceNo)) ?? wholeShop;

  static Future<void> gave(
    DatabaseExecutor db,
    int deviceNo,
    FieldView? view,
  ) =>
      SyncStore(db).write(viewKey(deviceNo), view?.signature);
}

/// WHAT ONE FIELD DEVICE SEES OF THIS DATABASE.
class FieldView {
  const FieldView._(this.deviceNo, this._place, this._placeUuid);

  final int deviceNo;
  final int _place;
  final String _placeUuid;

  /// For device [deviceNo] of the shop; null = it is no field device: it
  /// sees everything. Its own place is the one it sells from
  /// (`StockLedger.placeOfSql`). [isOne]: the device knows that it is one,
  /// whatever the list of devices says here (a main device that was promoted
  /// may not have heard that the owner had ended it — or the phone may not
  /// have heard the opposite).
  static Future<FieldView?> of(
    DatabaseExecutor db,
    int deviceNo, {
    bool isOne = false,
  }) async {
    final rows = await db.rawQuery(
      'SELECT d.field_copy, k.id, k.uuid FROM devices d LEFT JOIN stock_locations k '
      'ON k.id = ${StockLedger.placeOfSql('$deviceNo')} '
      'WHERE d.device_no = ? LIMIT 1',
      [deviceNo],
    );
    if (rows.isEmpty) return null;
    if (!isOne && rows.first['field_copy'] != 1) return null;
    final row = rows.first;
    return FieldView._(
      deviceNo,
      (row['id'] as int?) ?? 0,
      row['uuid'] == null ? '' : SyncSchema.uuidText(row['uuid']),
    );
  }

  /// The same on every device: the place by its uuid.
  String get signature => 'field:$_placeUuid';

  bool withholds(String table) => FieldCopy.withheldTables.contains(table);

  Set<String> columnsOf(String table) => FieldCopy.columnsOf(table);

  /// WHICH ROWS OF [table] the device holds: SQL over the alias [a]; null =
  /// all of them.
  String? where(String table, [String a = 't']) {
    if (withholds(table)) return '0';
    final sql = switch (table) {
      'stock_rules' ||
      'archived_stock' ||
      'stocktakes' =>
        'a.location_id = $_place',
      'stocktake_lines' =>
        'EXISTS (SELECT 1 FROM stocktakes vs WHERE vs.id = a.stocktake_id '
            'AND vs.location_id = $_place)',
      'stock_transfers' => _mine('a'),
      'stock_transfer_items' ||
      'transfer_receipts' =>
        'EXISTS (SELECT 1 FROM stock_transfers vh WHERE vh.id = a.transfer_id '
            'AND ${_mine('vh')})',
      'transfer_receipt_items' =>
        'EXISTS (SELECT 1 FROM transfer_receipts vr JOIN stock_transfers vh '
            'ON vh.id = vr.transfer_id WHERE vr.id = a.receipt_id '
            'AND ${_mine('vh')})',
      // What moved at its place, and both ends of its own transfers — it
      // holds their papers anyway. (A cost entry names no place.)
      'stock_movements' => '(a.location_id = $_place OR EXISTS (SELECT 1 '
          'FROM stock_transfer_items vt JOIN stock_transfers vh '
          'ON vh.id = vt.transfer_id WHERE vt.id = a.transfer_item_id '
          'AND ${_mine('vh')}) OR EXISTS (SELECT 1 '
          'FROM transfer_receipt_items vi JOIN transfer_receipts vr '
          'ON vr.id = vi.receipt_id JOIN stock_transfers vh '
          'ON vh.id = vr.transfer_id WHERE vi.id = a.receipt_item_id '
          'AND ${_mine('vh')}))',
      'audit_log' => '(a.action IN ('
          '${FieldCopy._engineActions.map((x) => "'$x'").join(', ')}) '
          "OR (a.device_id = '$deviceNo' AND ${FieldCopy._tellsNoCostSql}))",
      // (Whatever was paid out of its drawer stays there, corrected in the
      // shop or not: its shift is counted with it.)
      'expenses' => "(a.device_id = '$deviceNo' OR EXISTS (SELECT 1 "
          'FROM shifts vs WHERE vs.id = a.shift_id '
          "AND vs.opened_device_id = '$deviceNo'))",
      'shift_cash' ||
      'cash_movements' =>
        'EXISTS (SELECT 1 FROM shifts vs WHERE vs.id = a.shift_id '
            "AND vs.opened_device_id = '$deviceNo')",
      _ => null,
    };
    return sql?.replaceAll(RegExp(r'\ba\.'), '$a.');
  }

  String _mine(String a) =>
      '($a.from_location_id = $_place OR $a.to_location_id = $_place)';
}

/// THIS PHONE BECOMES A FIELD PHONE, OR STOPS BEING ONE (the owner changed it
/// on the main device; `helloOk` says so).
///
/// It sends everything it has first. Then, in one transaction with "nothing
/// unsent" ([become]), it shuts the tables it will not hold; then it forgets
/// what it holds of them, a small piece at a time ([forget]) — a sale waits
/// for one piece at most; a phone killed in between goes on at its next
/// start. The comparison with the main device that follows takes the rows of
/// other places.
abstract final class FieldPhone {
  /// `sync_state`: this phone has not finished forgetting.
  static const String forgetKey = 'field:forget';

  /// `sync_state`: this phone holds the whole shop again, and its rows still
  /// lack what was withheld: the next comparison takes them all anew.
  static const String refillKey = 'field:refill';

  /// `sync_state`: this phone has begun to forget and has not compared with
  /// the main device since. It threw away what waited here, too — so it must,
  /// also when the main device believes that it has given this phone
  /// everything of just this view (made an ordinary counter and a
  /// distributor's phone again, the connection cut in between: chaos 30820).
  static const String compareKey = 'field:compare';

  static Future<bool> isOne(DatabaseExecutor db) async {
    final rows = await db.query(
      'local_state',
      columns: ['field_copy'],
      where: 'id = 1',
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['field_copy'] == 1;
  }

  /// False: something was made meanwhile that must go up first.
  static Future<bool> become(Database db) => db.transaction((txn) async {
        if (await isOne(txn)) return true;
        if (!(await SyncRepository(txn).pendingUploads()).isEmpty) return false;
        final store = SyncStore(txn);
        await store.write(forgetKey, 1);
        await store.write(compareKey, 1);
        await store.write(refillKey, null);
        await txn.update(
          'local_state',
          {'field_copy': 1, 'ro_mask': FieldCopy.readOnlyMask},
          where: 'id = 1',
        );
        await AverageCosts.forgetAll(txn);
        await AverageCosts.refresh(txn);
        return true;
      });

  /// The whole shop again: what is missing comes with the comparison.
  static Future<void> stop(Database db) => db.transaction((txn) async {
        if (!await isOne(txn)) return;
        final store = SyncStore(txn);
        await store.write(forgetKey, null);
        await store.write(compareKey, null);
        await store.write(refillKey, 1);
        await txn.update(
          'local_state',
          {'field_copy': 0, 'ro_mask': SyncSchema.clientReadOnlyMask},
          where: 'id = 1',
        );
      });

  static Future<bool> mustForget(DatabaseExecutor db) async =>
      await SyncStore(db).readInt(forgetKey) == 1;

  static Future<bool> mustRefill(DatabaseExecutor db) async =>
      await SyncStore(db).readInt(refillKey) == 1;

  /// Whether this phone must compare everything with the main device, as it
  /// says in its greeting.
  static Future<bool> mustCompare(DatabaseExecutor db) async =>
      await mustRefill(db) || await SyncStore(db).readInt(compareKey) == 1;

  /// The comparison is through (in its last transaction).
  static Future<void> compared(DatabaseExecutor txn) async {
    final store = SyncStore(txn);
    if (await store.read(compareKey) != null) {
      await store.write(compareKey, null);
    }
  }

  /// Whether this phone lacks a part of the shop's books: it is a field
  /// phone, or has not got everything back yet. Such a phone is never made
  /// the main device.
  static Future<bool> holdsLess(DatabaseExecutor db) async =>
      await isOne(db) || await mustRefill(db);

  /// The comparison is through: this phone holds everything again.
  static Future<void> refilled(DatabaseExecutor txn) async {
    if (!await mustRefill(txn)) return;
    final head = await SyncRepository(txn).head();
    await SyncStore(txn).write(refillKey, head == 0 ? null : -head);
  }

  /// WHETHER WHAT THIS PHONE SENDS LEAVES THE WITHHELD COLUMNS OUT: it does
  /// not know them — also what it made until the comparison was through and
  /// has not sent yet. (The main device fills them in: `FieldCosts`.)
  static Future<bool> omitsCosts(DatabaseExecutor db) async {
    if (await isOne(db)) return true;
    final store = SyncStore(db);
    final until = await store.readInt(refillKey);
    if (until == 0) return false;
    return until > 0 || await store.readInt(SyncStore.pushed) < -until;
  }

  /// How many rows one step takes.
  static const int chunk = 200;

  /// Withheld tables that name rows of their own.
  static const Map<String, String> _ownLinks = {
    'supplier_transactions': 'reverses_id',
    'purchases': 'corrects_id',
  };

  /// Tables of this device alone that hold costs or names of suppliers.
  static const List<String> _ownLists = [
    'cost_change_items',
    'cost_changes',
    'import_rows',
    'import_runs',
    'stock_drafts',
  ];

  /// The levels of places whose movements went from this phone are 0 of
  /// nothing: no other device has such a row (chaos 31166).
  static Future<void> dropEmptyLevels(DatabaseExecutor txn) => txn.execute(
        'DELETE FROM stock_levels WHERE qty_thousandths = 0 AND NOT EXISTS '
        '(SELECT 1 FROM stock_movements m '
        'WHERE m.product_id = stock_levels.product_id '
        'AND m.location_id = stock_levels.location_id) AND NOT EXISTS '
        '(SELECT 1 FROM archived_stock a '
        'WHERE a.product_id = stock_levels.product_id '
        'AND a.location_id = stock_levels.location_id)',
      );

  /// FORGETS WHAT A FIELD PHONE DOES NOT HOLD. Never a row with a change the
  /// main device has not got ([become] waits for them; what was made since
  /// is this phone's own).
  static Future<void> forget(Database db, {int limit = chunk}) async {
    if (!await isOne(db)) return;
    // What is deleted is overwritten, not only given free — for as long as
    // this connection is open: the comparison deletes too.
    await db.rawQuery('PRAGMA secure_delete = ON');
    if (!await mustForget(db)) return;
    final identity = await SyncRepository(db).identity();
    if (identity == null) return;
    final view = await FieldView.of(db, identity.deviceNo, isOne: true);

    Future<int> piece(Future<int> Function(Transaction txn) work) =>
        db.transaction((txn) async {
          await txn.rawUpdate('UPDATE local_state SET paused = 1 WHERE id = 1');
          final n = await work(txn);
          await txn.rawUpdate('UPDATE local_state SET paused = 0 WHERE id = 1');
          return n;
        });
    Future<void> all(Future<int> Function(Transaction txn) work) async {
      while (await piece(work) > 0) {}
    }

    String unsent(String table) =>
        'EXISTS (SELECT 1 FROM change_log l WHERE '
        'l.tbl = ${SyncSchema.tableNo[table]} AND l.row_uuid = t.uuid)';

    // The links into the tables below go first.
    for (final MapEntry(key: table, value: columns)
        in FieldCopy.withheldColumns.entries) {
      final empty = {
        for (final row in await db.rawQuery('PRAGMA table_info("$table")'))
          if (columns.contains(row['name']))
            row['name']! as String: row['notnull'] == 1 ? '0' : 'NULL',
      };
      await all((txn) => txn.rawUpdate(
            'UPDATE "$table" SET '
            '${[for (final e in empty.entries) '"${e.key}" = ${e.value}'].join(', ')} '
            'WHERE rowid IN (SELECT rowid FROM "$table" WHERE '
            '${[for (final e in empty.entries) '"${e.key}" IS NOT ${e.value}'].join(' OR ')} '
            'LIMIT $limit)',
          ));
    }
    for (final table in FieldCopy.withheldTables) {
      // The links of a table into itself (what a payment took back, the
      // purchase one corrects) first: a piece cut between two rows would be
      // refused.
      if (_ownLinks[table] case final link?) {
        await all((txn) => txn.rawUpdate(
              'UPDATE "$table" SET $link = NULL WHERE rowid IN (SELECT rowid '
              'FROM "$table" WHERE $link IS NOT NULL LIMIT $limit)',
            ));
      }
      await all((txn) => txn.rawDelete(
            'DELETE FROM "$table" WHERE rowid IN '
            '(SELECT rowid FROM "$table" LIMIT $limit)',
          ));
    }
    if (view != null) {
      for (final table in FieldCopy.filteredTables) {
        // (Places the phone has not heard of yet: the comparison sorts them
        // out. Deleted here and visible after all, a row comes back.)
        final where = view.where(table);
        if (where == null) continue;
        // The newest first: what took a row back goes before that row.
        int? before;
        await all((txn) async {
          final some = [
            for (final row in await txn.rawQuery(
              'SELECT t.rowid AS r FROM "$table" t '
              'WHERE NOT COALESCE($where, 0) AND NOT ${unsent(table)} '
              '${before == null ? '' : 'AND t.rowid < $before '}'
              'ORDER BY t.rowid DESC LIMIT $limit',
            ))
              row['r']! as int,
          ];
          if (some.isEmpty) return 0;
          before = some.last;
          try {
            await txn.rawDelete(
              'DELETE FROM "$table" WHERE rowid IN (${some.join(', ')})',
            );
          } on DatabaseException {
            // One of them is still needed by something made here meanwhile
            // (a line counted for a stocktake of another place): it stays
            // until that is sent, and the comparison takes it.
            for (final row in some) {
              try {
                await txn.rawDelete('DELETE FROM "$table" WHERE rowid = $row');
              } on DatabaseException {
                continue;
              }
            }
          }
          return some.length;
        });
      }
    }
    await db.transaction((txn) async {
      for (final table in _ownLists) {
        await txn.delete(table);
      }
      final numbers = [
        for (final table in FieldCopy.withheldTables)
          SyncSchema.tableNo[table],
      ].join(', ');
      await txn.execute('DELETE FROM deleted_rows WHERE tbl IN ($numbers)');
      await dropEmptyLevels(txn);
      final store = SyncStore(txn);
      // Rows of the main device's that waited here, whole.
      await store.deletePrefix(SyncStore.pendingPrefix);
      await store.deletePrefix(ArchiveMirror.stashPrefix);
      await store.deletePrefix(ArchiveMirror.stockPrefix);
      await store.write(ArchiveMirror.headKey, null);
      await AverageCosts.forgetAll(txn);
      await AverageCosts.refresh(txn);
      await Schema14Followup.askForRewrite(txn);
      await store.write(forgetKey, null);
    });
  }
}
