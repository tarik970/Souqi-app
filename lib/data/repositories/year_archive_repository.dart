import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/voucher.dart';
import '../db/migrations/migration_v18.dart';
import '../db/sync_schema.dart';
import '../sync/archive_mirror.dart';
import '../sync/device_repository.dart';
import 'archive_repository.dart';
import 'audit_repository.dart';
import 'average_costs.dart';
import 'profit_repository.dart';
import 'stats_repository.dart';
import 'stock_ledger.dart';
import 'sync_repository.dart';

/// One "archive a year": the period, what it exported, the file — and
/// whether its invoices have all been removed yet.
class ArchiveRun {
  const ArchiveRun({
    required this.id,
    required this.createdAt,
    required this.from,
    required this.to,
    required this.label,
    required this.invoiceCount,
    required this.returnCount,
    required this.totalBaseMinor,
    required this.fileName,
    this.completedAt,
    this.stockCutMs,
  });

  final int id;
  final DateTime createdAt;

  /// Invoices made from [from] (inclusive) to [to] (exclusive).
  final DateTime from;
  final DateTime to;

  /// "2025", or the two dates of a period that is no calendar year.
  final String label;
  final int invoiceCount;
  final int returnCount;

  /// What its invoices that were not voided came to, in the base currency.
  final int totalBaseMinor;

  /// The archive file's name, as it was saved.
  final String fileName;

  /// Null while its invoices are still being removed: the run is then
  /// CONTINUED (never started again, never exported twice).
  final DateTime? completedAt;

  bool get isComplete => completedAt != null;

  /// Whether the run takes the STOCK MOVEMENTS of its invoices as well
  /// (`archive_runs.stock_cut`, app 2.0.7): null = begun by an older
  /// version, its movements stay; 0 = the averages at its end are not all
  /// kept yet; else its end.
  final int? stockCutMs;

  static ArchiveRun fromMap(Map<String, Object?> map) {
    DateTime at(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms as int, isUtc: true).toLocal();
    return ArchiveRun(
      id: map['id'] as int,
      createdAt: at(map['created_at']),
      from: at(map['range_from']),
      to: at(map['range_to']),
      label: map['label'] as String,
      invoiceCount: (map['invoice_count'] as int?) ?? 0,
      returnCount: (map['return_count'] as int?) ?? 0,
      totalBaseMinor: (map['total_base_minor'] as int?) ?? 0,
      fileName: map['file_name'] as String,
      completedAt:
          map['completed_at'] == null ? null : at(map['completed_at']),
      stockCutMs: map['stock_cut'] as int?,
    );
  }
}

/// A past calendar year that still has invoices in the database.
class ArchivableYear {
  const ArchivableYear({required this.year, required this.facts});

  final int year;
  final ArchiveRangeFacts facts;

  DateTime get from => DateTime(year);
  DateTime get to => DateTime(year + 1);
}

/// What a period holds right now — what an archive of it would export, and
/// what is compared with the written file before anything is removed.
class ArchiveRangeFacts {
  const ArchiveRangeFacts({
    this.invoices = 0,
    this.voided = 0,
    this.items = 0,
    this.returns = 0,
    this.returnItems = 0,
    this.totalBaseMinor = 0,
    this.returnsBaseMinor = 0,
  });

  /// Every invoice of the period, the voided ones too ([voided] of them).
  final int invoices;
  final int voided;
  final int items;

  /// The returns made from those invoices, whatever the date of the return.
  final int returns;
  final int returnItems;

  /// What the invoices that were not voided came to, and what the returns
  /// gave back, in the base currency.
  final int totalBaseMinor;
  final int returnsBaseMinor;

  @override
  bool operator ==(Object other) =>
      other is ArchiveRangeFacts &&
      other.invoices == invoices &&
      other.voided == voided &&
      other.items == items &&
      other.returns == returns &&
      other.returnItems == returnItems &&
      other.totalBaseMinor == totalBaseMinor &&
      other.returnsBaseMinor == returnsBaseMinor;

  @override
  int get hashCode => Object.hash(
        invoices,
        voided,
        items,
        returns,
        returnItems,
        totalBaseMinor,
        returnsBaseMinor,
      );

  @override
  String toString() => 'ArchiveRangeFacts(invoices: $invoices, '
      'voided: $voided, items: $items, returns: $returns, '
      'returnItems: $returnItems, total: $totalBaseMinor, '
      'returned: $returnsBaseMinor)';
}

/// Why a period cannot be archived.
enum ArchiveRefusal {
  /// It reaches into the current year: this year's invoices stay.
  currentYear,

  /// It holds no invoice.
  empty,

  /// Another archive is still removing its invoices: that one first.
  runPending,

  /// The invoices of the period are not what the written file holds (a
  /// return or a void landed in between): nothing is removed.
  changed,

  /// A stocktake that was begun in the period is still open (app 2.0.7): it
  /// compares what was counted with what there was THEN, which the archive
  /// makes unknown.
  stocktakeOpen,
}

class ArchiveRefusedException implements Exception {
  const ArchiveRefusedException(this.reason);

  final ArchiveRefusal reason;

  @override
  String toString() => 'ArchiveRefusedException(${reason.name})';
}

/// ARCHIVING OLD YEARS (app 1.2.0): what the database itself does of it —
/// the file is `YearArchiveService`'s (lib/data/backup/).
///
/// THE ONE RULE: at every moment, the invoices still in the database plus
/// the rows of `archived_days` are the whole truth, never more and never
/// less. [removeChunk] adds what a chunk of invoices and their returns come
/// to into `archived_days` and deletes those invoices IN ONE TRANSACTION —
/// so the statistics and the profit of any period read the same before the
/// archive, half way through it (also after a crash) and after it.
///
/// THE SAME RULE FOR THE STOCK (app 2.0.7): a level is the stock movements
/// plus the rows of `archived_stock`. The movements of the removed invoices
/// — sold, voided, returned within the period — are added up there per
/// product and place and go with their chunk; what a product cost on average
/// at the period's end is kept in `archived_costs` BEFORE anything goes
/// ([_keepCosts]). A return made after the period keeps its movement.
///
/// WHAT IS NEVER TOUCHED: the debt ledger (an entry only loses its link to
/// the invoice row, as with any deleted invoice — it keeps its amount and
/// the invoice NUMBER), the sold card codes (they keep their own sale
/// snapshots), customers, products, expenses; and of the stock: deliveries,
/// counts, losses and transfers.
class YearArchiveRepository {
  YearArchiveRepository(this._db);

  final Database _db;

  /// Invoices removed per transaction — the archive's own delete size.
  static const int chunkSize = ArchiveRepository.deleteChunkSize;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  /// The base currency's `decimal_places` — what [removeChunk] converts an
  /// invoice's discount with, as the statistics do.
  Future<int> baseDecimals() => baseDecimalsOf(_db);

  /// [baseDecimals], inside a transaction of somebody else's.
  static Future<int> baseDecimalsOf(DatabaseExecutor db) async {
    final stored = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.baseCurrencyCode],
      limit: 1,
    );
    final code = (stored.isEmpty ? null : stored.first['value'] as String?) ??
        SettingsKeys.defaults[SettingsKeys.baseCurrencyCode];
    final rows = await db.query(
      'currencies',
      columns: ['decimal_places'],
      where: 'code = ?',
      whereArgs: [code],
      limit: 1,
    );
    return rows.isEmpty ? 0 : (rows.first['decimal_places'] as int? ?? 0);
  }

  // ---- What can be archived ---------------------------------------------

  /// THE CURRENT YEAR STAYS: nothing from this moment on is ever archived —
  /// the start of the year of the LATER of the phone's clock and the newest
  /// invoice. An offline phone's clock can be a year behind after a flat
  /// battery; the newest sale is then the better witness of what "this
  /// year" is.
  Future<DateTime> boundary({DateTime? now}) async {
    final moment = (now ?? ShopClock.now()).toLocal();
    final newest = await ArchiveRepository(_db).newestInvoiceAt();
    final later =
        newest != null && newest.isAfter(moment) ? newest : moment;
    return DateTime(later.year);
  }

  /// The past calendar years that still have invoices, the oldest first.
  Future<List<ArchivableYear>> years({DateTime? now}) async {
    final rows = await _db.rawQuery('SELECT MIN(created_at) AS at FROM invoices');
    final oldest = rows.first['at'] as int?;
    if (oldest == null) return const [];
    final first = DateTime.fromMillisecondsSinceEpoch(oldest).year;
    final last = (await boundary(now: now)).year - 1;
    final years = <ArchivableYear>[];
    for (var year = first; year <= last; year++) {
      final found = await facts(DateTime(year), DateTime(year + 1));
      if (found.invoices > 0) {
        years.add(ArchivableYear(year: year, facts: found));
      }
    }
    return years;
  }

  /// What the period [from] (inclusive) – [to] (exclusive) holds.
  Future<ArchiveRangeFacts> facts(DateTime from, DateTime to) =>
      _facts(_db, from, to);

  static Future<ArchiveRangeFacts> _facts(
    DatabaseExecutor db,
    DateTime from,
    DateTime to,
  ) async {
    final range = [_ms(from), _ms(to)];
    const inRange = 'i.created_at >= ? AND i.created_at < ?';
    final row = (await db.rawQuery(
      'SELECT '
      '(SELECT COUNT(*) FROM invoices i WHERE $inRange) AS invoices, '
      '(SELECT COUNT(*) FROM invoices i WHERE $inRange '
      'AND i.voided_at IS NOT NULL) AS voided, '
      '(SELECT COALESCE(SUM(i.total_base_minor), 0) FROM invoices i '
      'WHERE $inRange AND i.voided_at IS NULL) AS total, '
      '(SELECT COUNT(*) FROM invoices i '
      'JOIN invoice_items it ON it.invoice_id = i.id WHERE $inRange) AS items, '
      '(SELECT COUNT(*) FROM invoices i '
      'JOIN invoice_returns r ON r.invoice_id = i.id WHERE $inRange) '
      'AS returns, '
      '(SELECT COALESCE(SUM(r.refund_base_minor), 0) FROM invoices i '
      'JOIN invoice_returns r ON r.invoice_id = i.id WHERE $inRange) '
      'AS returned, '
      '(SELECT COUNT(*) FROM invoices i '
      'JOIN invoice_returns r ON r.invoice_id = i.id '
      'JOIN invoice_return_items rt ON rt.return_id = r.id WHERE $inRange) '
      'AS return_items',
      [for (var i = 0; i < 7; i++) ...range],
    ))
        .first;
    int n(String key) => (row[key] as int?) ?? 0;
    return ArchiveRangeFacts(
      invoices: n('invoices'),
      voided: n('voided'),
      items: n('items'),
      returns: n('returns'),
      returnItems: n('return_items'),
      totalBaseMinor: n('total'),
      returnsBaseMinor: n('returned'),
    );
  }

  /// Why [from] – [to] cannot be archived now; null when it can.
  Future<ArchiveRefusal?> refusalOf(
    DateTime from,
    DateTime to, {
    DateTime? now,
  }) async {
    if (!to.isAfter(from) || to.isAfter(await boundary(now: now))) {
      return ArchiveRefusal.currentYear;
    }
    if (await pendingRun() != null) return ArchiveRefusal.runPending;
    if ((await facts(from, to)).invoices == 0) return ArchiveRefusal.empty;
    if (await _countsFrom(_db, to)) return ArchiveRefusal.stocktakeOpen;
    return null;
  }

  static Future<bool> _countsFrom(DatabaseExecutor db, DateTime to) async =>
      (await db.rawQuery(
        "SELECT 1 FROM stocktakes WHERE status = 'OPEN' AND opened_at < ? "
        'LIMIT 1',
        [_ms(to)],
      ))
          .isNotEmpty;

  // ---- Runs ---------------------------------------------------------------

  /// Every archive made on this database, the newest first.
  Future<List<ArchiveRun>> runs() async {
    final rows = await _db.query('archive_runs', orderBy: 'id DESC');
    return rows.map(ArchiveRun.fromMap).toList();
  }

  /// The archive that has not finished removing its invoices, if any.
  Future<ArchiveRun?> pendingRun() async {
    final rows = await _db.query(
      'archive_runs',
      where: 'completed_at IS NULL',
      orderBy: 'id ASC',
      limit: 1,
    );
    return rows.isEmpty ? null : ArchiveRun.fromMap(rows.first);
  }

  /// How many invoices of [run] are still in the database — the ones it
  /// takes: a sale that reached the main device after the run had begun is
  /// not one of them (`ArchiveMirror.lateIds`).
  Future<int> remaining(ArchiveRun run) => _left(_db, run);

  static Future<int> _left(DatabaseExecutor db, ArchiveRun run) async {
    final late = await ArchiveMirror.lateIdsOf(db, run.id);
    return Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM invoices i '
            'WHERE i.created_at >= ? AND i.created_at < ?${_notIn(late)}',
            [_ms(run.from), _ms(run.to)],
          ),
        ) ??
        0;
  }

  /// " AND i.id NOT IN (…)" for the invoices a run leaves alone.
  static String _notIn(Iterable<int> keep) =>
      keep.isEmpty ? '' : ' AND i.id NOT IN (${keep.join(', ')})';

  /// THE DEVICES THAT MAY STILL HOLD SALES OF A PERIOD THAT ENDED AT [end]
  /// (app 1.4.3; asked on the main device before a year is archived): every
  /// device of the shop that has not connected since [end], or that said at
  /// its last word that it had records it had not sent. What such a device
  /// brings later is kept as an ordinary invoice beside the archive (a late
  /// sale) — the owner is asked whether to wait for it instead. Empty on a
  /// device that has no other devices.
  Future<List<ShopDevice>> devicesBehind(DateTime end) async {
    if (await SyncRepository(_db).role() != DeviceRole.hub) return const [];
    return [
      for (final device in await DeviceRepository(_db).devices())
        if (!device.isHub &&
            device.isActive &&
            (device.lastSeenAt == null ||
                device.lastSeenAt!.isBefore(end) ||
                (device.pendingUploads ?? 0) > 0 ||
                device.waitingRows > 0))
          device,
    ];
  }

  /// SEVERAL DEVICES: ARCHIVING IS THE MAIN DEVICE'S (app 1.4.3; refused on
  /// every paired device in 1.4.0–1.4.2). The main device archives as a
  /// standalone one does; its `archive_runs` row and `archived_days` travel,
  /// and a counter removes its own copy of the period by itself once the
  /// run is complete (`ArchiveMirror` — never through [begin] /
  /// [removeChunk]). A counter asked to archive by hand throws
  /// [PairedDeviceException] before anything is written.
  static Future<void> _notWhilePaired(DatabaseExecutor db) async {
    if (await SyncRepository(db).role() == DeviceRole.client) {
      throw const PairedDeviceException(PairedRefusal.archive);
    }
  }

  /// STARTS THE REMOVAL of a period whose archive file was written, checked
  /// and saved: records the run. Nothing is removed yet ([removeChunk]).
  /// Refused on a paired device ([_notWhilePaired]), like [removeChunk].
  ///
  /// [exported] is what the FILE holds. If the period no longer holds
  /// exactly that — a return or a void landed between the export and now —
  /// the run is refused ([ArchiveRefusal.changed]) and nothing is removed:
  /// the file is made again.
  Future<ArchiveRun> begin({
    required DateTime from,
    required DateTime to,
    required String label,
    required String fileName,
    required ArchiveRangeFacts exported,
    DateTime? now,
  }) async {
    final limit = await boundary(now: now);
    // A year the main device before this one had finished may still wait
    // here (`ArchiveMirror`): that first, or its sales would be added up
    // twice. The file no longer fits then, and is made again.
    final mirror = ArchiveMirror(_db);
    if (await SyncRepository(_db).role() != DeviceRole.client &&
        await mirror.hasWork()) {
      await mirror.run();
    }
    return _db.transaction((txn) async {
      await _notWhilePaired(txn);
      if (!to.isAfter(from) || to.isAfter(limit)) {
        throw const ArchiveRefusedException(ArchiveRefusal.currentYear);
      }
      final pending = await txn.query(
        'archive_runs',
        columns: ['id'],
        where: 'completed_at IS NULL',
        limit: 1,
      );
      if (pending.isNotEmpty) {
        throw const ArchiveRefusedException(ArchiveRefusal.runPending);
      }
      final live = await _facts(txn, from, to);
      if (live.invoices == 0) {
        throw const ArchiveRefusedException(ArchiveRefusal.empty);
      }
      if (live != exported) {
        throw const ArchiveRefusedException(ArchiveRefusal.changed);
      }
      if (await _countsFrom(txn, to)) {
        throw const ArchiveRefusedException(ArchiveRefusal.stocktakeOpen);
      }
      final id = await txn.insert('archive_runs', {
        'created_at': _ms(now ?? ShopClock.now()),
        'range_from': _ms(from),
        'range_to': _ms(to),
        'label': label,
        'invoice_count': live.invoices,
        'return_count': live.returns,
        'total_base_minor': live.totalBaseMinor,
        'file_name': fileName,
        'stock_cut': 0,
      });
      return ArchiveRun.fromMap(
        (await txn.query('archive_runs', where: 'id = ?', whereArgs: [id]))
            .single,
      );
    });
  }

  /// REMOVES UP TO [limit] INVOICES of [run], the oldest first, and returns
  /// how many went — 0 when none is left.
  ///
  /// One transaction: what those invoices and their returns come to is added
  /// to `archived_days` (per LOCAL day — a sale on its own day, a return on
  /// the day of the RETURN; a voided invoice adds nothing), and the invoices
  /// are deleted (their lines, returns and return lines cascade). The
  /// figures are the ones `StatsRepository.summary` and
  /// `ProfitRepository.summary` sum, taken with their own expressions.
  ///
  /// [baseDecimals] is the base currency's `decimal_places` (the discount of
  /// an invoice is converted to the base currency with it, as the statistics
  /// do).
  Future<int> removeChunk(
    ArchiveRun run, {
    required int baseDecimals,
    int limit = chunkSize,
  }) async {
    await _keepCosts(run);
    return _db.transaction((txn) async {
        await _notWhilePaired(txn);
        final from = _ms(run.from);
        final to = _ms(run.to);
        return foldChunk(
          txn,
          runId: run.id,
          from: from,
          to: to,
          baseDecimals: baseDecimals,
          limit: limit,
          keep: {
            // A sale that arrived after the run had begun stays an invoice.
            ...await ArchiveMirror.lateIdsOf(txn, run.id),
            // One a device is correcting waits for that correction (it is
            // still counted by [remaining]: the run finishes after it).
            ...await ArchiveMirror.claimedIds(txn, from, to),
          },
        );
      });
  }

  /// Products per step of [_keepCosts].
  static const int costBlock = 200;

  /// WHAT EVERY PRODUCT COSTS ON AVERAGE AT THE END OF [run], kept before
  /// its first movement goes: from then on the averages start there
  /// (`AverageCosts`). In steps of [costBlock] products, each a short
  /// transaction; the last one says where the movements are cut
  /// (`stock_cut`). Killed in between, it starts again. Does nothing once
  /// that is said, or for a run of an older version.
  ///
  /// A period that ends before one archived earlier needs no averages: they
  /// start at the later end already.
  Future<void> _keepCosts(ArchiveRun run) async {
    Future<Map<String, Object?>?> state(DatabaseExecutor db) async {
      final rows = await db.rawQuery(
        'SELECT uuid, stock_cut, ${MigrationV18.cutSql} AS cut, '
        '(SELECT COALESCE(MAX(m.id), 0) FROM stock_movements m) AS last_id '
        'FROM archive_runs WHERE id = ?',
        [run.id],
      );
      return rows.isEmpty ? null : rows.first;
    }

    final first = await state(_db);
    if (first == null || first['stock_cut'] != 0) return;
    final to = _ms(run.to);
    final end = DateTime.fromMillisecondsSinceEpoch(to - 1, isUtc: true);
    final since = await AverageCosts.since(_db);
    final needed = since != null && (first['cut']! as int) < to;
    await _notWhilePaired(_db);

    Future<void> keep(Transaction txn, List<int> products) async {
      final madeAt = _ms(ShopClock.now());
      final averages = await AverageCosts.at(txn, products, end, since: since);
      final uuids = {
        for (final row in await txn.query(
          'products',
          columns: ['id', 'uuid'],
          where: 'id IN (${products.join(', ')})',
        ))
          row['id']! as int: row['uuid'],
      };
      for (final id in products) {
        final average = averages[id];
        final where = [run.id, id];
        if (average?.averageE6 == null || average!.currencyCode == null) {
          await txn.delete(
            'archived_costs',
            where: 'archive_id = ? AND product_id = ?',
            whereArgs: where,
          );
          continue;
        }
        final values = {
          'average_e6': average.averageE6,
          'cost_currency_code': average.currencyCode,
          'made_at': madeAt,
        };
        final updated = await txn.update(
          'archived_costs',
          values,
          where: 'archive_id = ? AND product_id = ?',
          whereArgs: where,
        );
        if (updated > 0) continue;
        await txn.insert('archived_costs', {
          ...values,
          'uuid': StockIds.archivedCost(first['uuid'], uuids[id]),
          'archive_id': run.id,
          'product_id': id,
        });
      }
    }

    if (needed) {
      final products = [
        for (final row in await _db.rawQuery(
          'SELECT product_id FROM stock_costs ORDER BY product_id',
        ))
          row['product_id']! as int,
      ];
      for (var at = 0; at < products.length; at += costBlock) {
        final some = products.skip(at).take(costBlock).toList();
        await _db.transaction((txn) => keep(txn, some));
      }
    }
    await _db.transaction((txn) async {
      await _notWhilePaired(txn);
      final now = await state(txn);
      if (now == null || now['stock_cut'] != 0) return;
      if (needed) {
        // What a delivery that arrived meanwhile changed.
        final again = [
          for (final row in await txn.rawQuery(
            'SELECT DISTINCT product_id FROM stock_movements '
            'WHERE id > ? AND moved_at < ? AND product_id IS NOT NULL',
            [first['last_id'], to],
          ))
            row['product_id']! as int,
        ];
        if (again.isNotEmpty) await keep(txn, again);
      }
      await txn.update(
        'archive_runs',
        {'stock_cut': to},
        where: 'id = ?',
        whereArgs: [run.id],
      );
      await AverageCosts.refresh(txn);
    });
  }

  /// THE BODY OF [removeChunk], for whoever removes a period's invoices in
  /// a transaction of its own: the main device ([removeChunk]) and a
  /// counter that follows a finished archive (`ArchiveMirror.step`).
  ///
  /// [keep]: invoices (ids) of the period that are NOT taken — they stay
  /// invoices. [quiet]: the sync triggers stand still for the days as well
  /// (a counter: nothing of this is a change of its own to send); the days
  /// it has no row for are made by [newDay] (with the uuid they must have).
  ///
  /// THE STOCK MOVEMENTS of the chunk — sold, voided, returned, dated within
  /// the period — go with it into `archived_stock`, silently on every
  /// device: the main device says those rows once, at the end ([complete]).
  /// [newStock]: told of every row of it that is made here.
  static Future<int> foldChunk(
    Transaction txn, {
    required int runId,
    required int from,
    required int to,
    required int baseDecimals,
    int limit = chunkSize,
    Iterable<int> keep = const [],
    bool quiet = false,
    Future<void> Function(int day)? newDay,
    Future<void> Function(Uint8List uuid)? newStock,
  }) async {
        final not = _notIn(keep);
        final chunk = await txn.rawQuery(
          'SELECT i.id, i.created_at FROM invoices i '
          'WHERE i.created_at >= ? AND i.created_at < ?$not '
          'ORDER BY i.created_at ASC, i.id ASC LIMIT ?',
          [from, to, limit],
        );
        if (chunk.isEmpty) return 0;
        // The chunk is everything of the period up to and including its
        // last row — earlier chunks are gone already.
        final lastAt = chunk.last['created_at'] as int;
        final lastId = chunk.last['id'] as int;
        final inChunk = 'i.created_at >= ? AND '
            '(i.created_at < ? OR (i.created_at = ? AND i.id <= ?))$not';
        final args = [from, lastAt, lastAt, lastId];

        final days = <int, _Day>{};
        _Day dayOf(Object? ms) => days.putIfAbsent(
              _ms(startOfDay(
                DateTime.fromMillisecondsSinceEpoch(ms as int),
              )),
              _Day.new,
            );
        int n(Map<String, Object?> row, String key) =>
            (row[key] as int?) ?? 0;

        const covered = 'it.cost_base_minor IS NOT NULL '
            'AND it.net_base_minor IS NOT NULL';
        final invoices = await txn.rawQuery(
          'SELECT i.created_at AS at, i.voided_at AS voided_at, '
          'i.total_base_minor AS total, i.tax_base_minor AS tax, '
          '${StatsRepository.discountBaseSql(baseDecimals)} AS discount, '
          '(SELECT COALESCE(SUM(it.net_base_minor), 0) FROM invoice_items it '
          'WHERE it.invoice_id = i.id AND $covered) AS covered, '
          '(SELECT COALESCE(SUM(it.cost_base_minor), 0) FROM invoice_items it '
          'WHERE it.invoice_id = i.id AND $covered) AS cogs '
          'FROM invoices i LEFT JOIN currencies c ON c.code = i.currency_code '
          'WHERE $inChunk',
          args,
        );
        for (final row in invoices) {
          // A voided invoice sold nothing: it is in the file, in no figure.
          if (row['voided_at'] != null) continue;
          dayOf(row['at'])
            ..invoiceCount += 1
            ..total += n(row, 'total')
            ..discount += n(row, 'discount')
            ..tax += n(row, 'tax')
            ..coveredNet += n(row, 'covered')
            ..cogs += n(row, 'cogs');
        }

        final returns = await txn.rawQuery(
          'SELECT r.created_at AS at, r.refund_base_minor AS refund, '
          'r.tax_base_minor AS tax, '
          '${ProfitRepository.returnNetSql} AS all_net, '
          '(SELECT COALESCE(SUM(it.net_base_minor), 0) '
          'FROM invoice_return_items it '
          'WHERE it.return_id = r.id AND $covered) AS net, '
          '(SELECT COALESCE(SUM(it.cost_base_minor), 0) '
          'FROM invoice_return_items it '
          'WHERE it.return_id = r.id AND $covered) AS cost '
          'FROM invoices i JOIN invoice_returns r ON r.invoice_id = i.id '
          'WHERE $inChunk',
          args,
        );
        for (final row in returns) {
          dayOf(row['at'])
            ..returnCount += 1
            ..returns += n(row, 'refund')
            ..returnsTax += n(row, 'tax')
            ..returnsNet += n(row, 'all_net')
            ..returnedNet += n(row, 'net')
            ..returnedCogs += n(row, 'cost');
        }

        if (quiet) {
          await txn.update('local_state', {'paused': 1}, where: 'id = 1');
        }
        if (newDay != null) {
          for (final day in days.keys) {
            await newDay(day);
          }
        }
        final batch = txn.batch();
        for (final MapEntry(key: day, value: sums) in days.entries) {
          if (newDay == null) {
            batch.rawInsert(
              'INSERT OR IGNORE INTO archived_days (archive_id, day_start) '
              'VALUES (?, ?)',
              [runId, day],
            );
          }
          batch.rawUpdate(
              'UPDATE archived_days SET '
              'invoice_count = invoice_count + ?, '
              'total_base_minor = total_base_minor + ?, '
              'discount_base_minor = discount_base_minor + ?, '
              'tax_base_minor = tax_base_minor + ?, '
              'return_count = return_count + ?, '
              'returns_base_minor = returns_base_minor + ?, '
              'returns_tax_base_minor = returns_tax_base_minor + ?, '
              'returns_net_base_minor = returns_net_base_minor + ?, '
              'covered_net_base_minor = covered_net_base_minor + ?, '
              'cogs_base_minor = cogs_base_minor + ?, '
              'returned_net_base_minor = returned_net_base_minor + ?, '
              'returned_cogs_base_minor = returned_cogs_base_minor + ? '
              'WHERE archive_id = ? AND day_start = ?',
              [
                sums.invoiceCount,
                sums.total,
                sums.discount,
                sums.tax,
                sums.returnCount,
                sums.returns,
                sums.returnsTax,
                sums.returnsNet,
                sums.coveredNet,
                sums.cogs,
                sums.returnedNet,
                sums.returnedCogs,
                runId,
                day,
              ],
            );
        }
        await batch.commit(noResult: true);

        // ONE RECORD FOR THE WHOLE PERIOD, NOT ONE PER INVOICE (app 1.3.0):
        // the sync triggers stand still for this delete. What tells another
        // device that the period is gone is the archive run itself (a row
        // with a uuid, its `from` and `to`) and the days kept above — a
        // tombstone and a change-log line for every invoice would hand back
        // the space the archive is made to free.
        await txn.update('local_state', {'paused': 1}, where: 'id = 1');
        await _foldStock(txn, runId, to, inChunk, args, newStock);
        final removed = await txn.rawDelete(
          'DELETE FROM invoices WHERE id IN ('
          'SELECT i.id FROM invoices i WHERE $inChunk)',
          args,
        );
        await txn.update('local_state', {'paused': 0}, where: 'id = 1');
        if (removed != chunk.length) {
          // Rolls the whole chunk back: its days and its delete.
          throw StateError(
            'archive chunk: $removed removed, ${chunk.length} counted',
          );
        }
        return removed;
  }

  /// The movements of the invoices [inChunk] ([args]), added up into
  /// `archived_stock` and removed. The sync triggers stand still.
  static Future<void> _foldStock(
    Transaction txn,
    int runId,
    int to,
    String inChunk,
    List<Object?> args,
    Future<void> Function(Uint8List uuid)? newStock,
  ) async {
    final run = (await txn.rawQuery(
      'SELECT uuid, stock_cut FROM archive_runs WHERE id = ?',
      [runId],
    ))
        .first;
    if (((run['stock_cut'] as int?) ?? 0) == 0) return;
    // (What a return threw into the bin is a loss, and stays.)
    final taken = "m.type IN ('SALE', 'SALE_VOID', 'RETURN') "
        'AND m.moved_at < $to';
    final ids = 'SELECT m.id FROM invoices i '
        'JOIN stock_movements m ON m.invoice_id = i.id '
        'WHERE $inChunk AND $taken '
        'UNION SELECT m.id FROM invoices i '
        'JOIN invoice_returns r ON r.invoice_id = i.id '
        'JOIN stock_movements m ON m.return_id = r.id '
        'WHERE $inChunk AND $taken';
    final sums = await txn.rawQuery(
      'SELECT m.product_id, m.location_id, p.uuid AS product, '
      'k.uuid AS place, SUM(m.qty_thousandths) AS qty, '
      "SUM(CASE WHEN m.type = 'RETURN' THEN 0 ELSE -m.qty_thousandths END) "
      "AS sold, MAX(CASE WHEN m.type = 'SALE' THEN m.moved_at END) AS last "
      'FROM stock_movements m JOIN products p ON p.id = m.product_id '
      'JOIN stock_locations k ON k.id = m.location_id '
      'WHERE m.id IN ($ids) GROUP BY m.product_id, m.location_id',
      [...args, ...args],
    );
    for (final sum in sums) {
      final key = [runId, sum['product_id'], sum['location_id']];
      final updated = await txn.rawUpdate(
        'UPDATE archived_stock SET qty_thousandths = qty_thousandths + ?, '
        'sold_thousandths = sold_thousandths + ?, '
        'last_sale_at = CASE WHEN last_sale_at IS NULL OR last_sale_at < ? '
        'THEN ? ELSE last_sale_at END, row_version = row_version + 1, '
        'updated_at = ${SyncSchema.shopNowSql} '
        'WHERE archive_id = ? AND product_id = ? AND location_id = ?',
        [sum['qty'], sum['sold'], sum['last'] ?? -1, sum['last'], ...key],
      );
      if (updated > 0) continue;
      final uuid =
          StockIds.archivedStock(run['uuid'], sum['product'], sum['place']);
      await txn.rawInsert(
        'INSERT INTO archived_stock (archive_id, product_id, location_id, '
        'qty_thousandths, sold_thousandths, last_sale_at, uuid, device_id, '
        'row_version, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, '
        '${SyncSchema.deviceSql}, 1, ${SyncSchema.shopNowSql}, '
        '${SyncSchema.shopNowSql})',
        [...key, sum['qty'], sum['sold'], sum['last'], uuid],
      );
      await newStock?.call(uuid);
    }
    await txn.rawDelete(
      'DELETE FROM stock_movements WHERE id IN ($ids)',
      [...args, ...args],
    );
  }

  /// Marks [run] finished — once none of its invoices is left — and writes
  /// the audit line. Returns false (and changes nothing) while some remain.
  /// (A late sale is not one of its invoices: [remaining].)
  ///
  /// The other devices hear of what its movements added up to now: one line
  /// for each row of `archived_stock`, before the line of the finished run.
  Future<bool> complete(ArchiveRun run, {DateTime? now}) =>
      _db.transaction((txn) async {
        if (await _left(txn, run) > 0) return false;
        final at = now ?? ShopClock.now();
        final pending = await txn.query(
          'archive_runs',
          columns: ['id'],
          where: 'id = ? AND completed_at IS NULL',
          whereArgs: [run.id],
        );
        if (pending.isNotEmpty) await _tellStock(txn, run.id);
        final updated = await txn.update(
          'archive_runs',
          {'completed_at': _ms(at)},
          where: 'id = ? AND completed_at IS NULL',
          whereArgs: [run.id],
        );
        if (updated == 0) return true; // Finished before: logged before.
        await AuditRepository(txn).log(
          AuditAction.archiveYear,
          entityType: 'archive',
          entityId: run.id,
          details: {
            'label': run.label,
            'invoices': run.invoiceCount,
            'file': run.fileName,
            'amount': run.totalBaseMinor,
          },
          at: at,
        );
        return true;
      });

  static Future<void> _tellStock(Transaction txn, int runId) async {
    await txn.update('local_state', {'paused': 1}, where: 'id = 1');
    await txn.rawUpdate(
      'UPDATE archived_stock SET row_version = row_version + 1, '
      'device_id = ${SyncSchema.deviceSql}, '
      'updated_at = ${SyncSchema.shopNowSql} WHERE archive_id = ?',
      [runId],
    );
    await txn.rawInsert(
      'INSERT INTO change_log (tbl, row_uuid, op, at, device_no) '
      'SELECT ${SyncSchema.tableNo['archived_stock']}, s.uuid, '
      '${SyncSchema.opInsert}, ${SyncSchema.shopNowSql}, '
      '${SyncSchema.deviceNoSql} FROM archived_stock s '
      'WHERE s.archive_id = ? ORDER BY s.id',
      [runId],
    );
    await txn.update('local_state', {'paused': 0}, where: 'id = 1');
  }
}

/// What one local day of a chunk adds to `archived_days`.
class _Day {
  int invoiceCount = 0;
  int total = 0;
  int discount = 0;
  int tax = 0;
  int returnCount = 0;
  int returns = 0;
  int returnsTax = 0;
  int returnsNet = 0;
  int coveredNet = 0;
  int cogs = 0;
  int returnedNet = 0;
  int returnedCogs = 0;
}
