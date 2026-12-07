import 'package:sqflite/sqflite.dart';

import '../../core/constants/settings_keys.dart';
import '../../core/utils/date_ranges.dart';
import '../../core/utils/shop_clock.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/voucher.dart';
import 'archive_repository.dart';
import 'audit_repository.dart';
import 'profit_repository.dart';
import 'stats_repository.dart';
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
/// WHAT IS NEVER TOUCHED: the debt ledger (an entry only loses its link to
/// the invoice row, as with any deleted invoice — it keeps its amount and
/// the invoice NUMBER), the sold card codes (they keep their own sale
/// snapshots), customers, products, expenses.
class YearArchiveRepository {
  YearArchiveRepository(this._db);

  final Database _db;

  /// Invoices removed per transaction — the archive's own delete size.
  static const int chunkSize = ArchiveRepository.deleteChunkSize;

  static int _ms(DateTime at) => at.toUtc().millisecondsSinceEpoch;

  /// The base currency's `decimal_places` — what [removeChunk] converts an
  /// invoice's discount with, as the statistics do.
  Future<int> baseDecimals() async {
    final stored = await _db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [SettingsKeys.baseCurrencyCode],
      limit: 1,
    );
    final code = (stored.isEmpty ? null : stored.first['value'] as String?) ??
        SettingsKeys.defaults[SettingsKeys.baseCurrencyCode];
    final rows = await _db.query(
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
    return null;
  }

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

  /// How many invoices of [run] are still in the database.
  Future<int> remaining(ArchiveRun run) => ArchiveRepository(_db)
      .countMatching(ArchiveFilter(from: run.from, to: run.to));

  /// SEVERAL DEVICES (app 1.4.0): a device that is part of a shop — its Hub
  /// or a client — archives nothing. The removal deletes a year of invoices
  /// and folds them into `archived_days`; the other devices would keep
  /// those invoices AND receive the folded days: every figure of the year
  /// twice. Until the sync carries an archive, it is done on a shop of one
  /// device ("first remove the devices / leave the shop"). Throws
  /// [PairedDeviceException] before anything is written; nothing on a
  /// standalone device.
  static Future<void> _notWhilePaired(DatabaseExecutor db) async {
    if ((await SyncRepository(db).role()).isPaired) {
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
      final id = await txn.insert('archive_runs', {
        'created_at': _ms(now ?? ShopClock.now()),
        'range_from': _ms(from),
        'range_to': _ms(to),
        'label': label,
        'invoice_count': live.invoices,
        'return_count': live.returns,
        'total_base_minor': live.totalBaseMinor,
        'file_name': fileName,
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
  }) =>
      _db.transaction((txn) async {
        await _notWhilePaired(txn);
        final from = _ms(run.from);
        final chunk = await txn.rawQuery(
          'SELECT i.id, i.created_at FROM invoices i '
          'WHERE i.created_at >= ? AND i.created_at < ? '
          'ORDER BY i.created_at ASC, i.id ASC LIMIT ?',
          [from, _ms(run.to), limit],
        );
        if (chunk.isEmpty) return 0;
        // The chunk is everything of the period up to and including its
        // last row — earlier chunks are gone already.
        final lastAt = chunk.last['created_at'] as int;
        final lastId = chunk.last['id'] as int;
        const inChunk = 'i.created_at >= ? AND '
            '(i.created_at < ? OR (i.created_at = ? AND i.id <= ?))';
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

        final batch = txn.batch();
        for (final MapEntry(key: day, value: sums) in days.entries) {
          batch
            ..rawInsert(
              'INSERT OR IGNORE INTO archived_days (archive_id, day_start) '
              'VALUES (?, ?)',
              [run.id, day],
            )
            ..rawUpdate(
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
                run.id,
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
      });

  /// Marks [run] finished — once none of its invoices is left — and writes
  /// the audit line. Returns false (and changes nothing) while some remain.
  Future<bool> complete(ArchiveRun run, {DateTime? now}) =>
      _db.transaction((txn) async {
        final left = Sqflite.firstIntValue(await txn.rawQuery(
              'SELECT COUNT(*) FROM invoices '
              'WHERE created_at >= ? AND created_at < ?',
              [_ms(run.from), _ms(run.to)],
            )) ??
            0;
        if (left > 0) return false;
        final at = now ?? ShopClock.now();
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
