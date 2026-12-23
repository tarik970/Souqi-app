import 'package:sqflite/sqflite.dart';

import '../../core/format/series_number.dart';
import '../../core/utils/normalize.dart';
import '../../domain/models/hub_only.dart';
import '../../domain/models/invoice.dart';
import '../../domain/models/voucher.dart';
import 'activity_log.dart';
import 'audit_repository.dart';
import 'list_filter.dart';
import 'sync_repository.dart';

/// What the archive list shows for one invoice. Deliberately NOT a whole
/// [Invoice]: a page of 30 rows must not drag 300 item rows with it.
class ArchiveEntry {
  const ArchiveEntry({
    required this.id,
    required this.invoiceNo,
    required this.createdAt,
    required this.currencyCode,
    required this.totalMinor,
    required this.totalBaseMinor,
    this.customerName,
    required this.itemCount,
    this.isVoided = false,
    this.returnCount = 0,
    this.seriesPrefix,
    this.userName,
    this.voidedByName,
  });

  final int id;

  /// WHO AND WHERE (app 1.4.5). The device that made the invoice is in its
  /// number; the names are read only when the list asks for them (a shop
  /// with users): who recorded the sale and, for a voided one, who voided
  /// it — today's names of those users.
  int get deviceNo => deviceNumberOf(invoiceNo);
  final String? userName;
  final String? voidedByName;

  /// The "Device prefix" the number was given with (app 1.3.0); null = none.
  final String? seriesPrefix;

  /// The number the invoice is stored under; what is shown is [seriesNo].
  final int invoiceNo;

  /// The number a person sees (app 1.4.0): see `Invoice.seriesNo`.
  int get seriesNo => seriesNumberOf(invoiceNo);
  final DateTime createdAt;
  final String currencyCode;
  final int totalMinor;
  final int totalBaseMinor;
  final String? customerName;
  final int itemCount;

  /// The invoice was voided: listed with its "VOID" mark, counted nowhere.
  final bool isVoided;

  /// How many return documents were made from it.
  final int returnCount;

  static ArchiveEntry fromRow(Map<String, Object?> row) => ArchiveEntry(
        isVoided: row['voided_at'] != null,
        returnCount: (row['return_count'] as int?) ?? 0,
        id: row['id'] as int,
        invoiceNo: row['invoice_no'] as int,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at'] as int,
          isUtc: true,
        ),
        currencyCode: row['currency_code'] as String,
        totalMinor: row['total_minor'] as int,
        totalBaseMinor: row['total_base_minor'] as int,
        customerName: row['customer_name'] as String?,
        itemCount: (row['item_count'] as int?) ?? 0,
        seriesPrefix: shownPrefixOf(
          row['series_prefix'] as String?,
          row['invoice_no'] as int?,
        ),
        userName: row[RowAuthor.column] as String?,
        voidedByName: row['voided_by_name'] as String?,
      );

  /// Where the next page starts. Paging by this pair instead of an OFFSET
  /// keeps page 500 as fast as page 1.
  ArchiveCursor get cursor => ArchiveCursor(createdAt: createdAt, id: id);
}

class ArchiveCursor {
  const ArchiveCursor({required this.createdAt, required this.id});

  final DateTime createdAt;
  final int id;
}

/// The date-range buttons of the archive and the statistics screen.
enum ArchivePeriod { all, today, yesterday, thisWeek, thisMonth, custom }

/// What the archive lists: every invoice, the voided ones, or the return
/// documents.
enum ArchiveStatus {
  all,

  /// Only invoices that were voided.
  voided,

  /// The RETURN documents of the period (by the date of the return). For a
  /// query that is about invoices, this means "invoices that have returns".
  returns,
}

/// The archive's filters. Every field is optional and they combine with AND.
class ArchiveFilter {
  const ArchiveFilter({
    this.from,
    this.to,
    this.invoiceNo,
    this.invoicePrefix,
    this.productQuery = '',
    this.customerQuery = '',
    this.preset = ArchivePeriod.all,
    this.status = ArchiveStatus.all,
  });

  /// All / Voided / Returns.
  final ArchiveStatus status;

  /// Inclusive lower bound / exclusive upper bound on `created_at`.
  final DateTime? from;
  final DateTime? to;

  /// The number typed in the search box — a SERIES number (app 1.4.0):
  /// "123" finds invoice 123 of EVERY device of the shop ("123" and
  /// "B-123"), each listed with its prefix.
  final int? invoiceNo;

  /// The prefix typed in front of [invoiceNo] (app 1.4.1), upper case:
  /// "B-123" finds invoice 123 of the device whose numbers read "B-…"
  /// and nobody else's. Null = none was typed. Without [invoiceNo] it
  /// means nothing.
  final String? invoicePrefix;

  /// The typed number as `TypedDocumentNumber`, or null.
  TypedDocumentNumber? get typedNumber => invoiceNo == null
      ? null
      : TypedDocumentNumber(invoiceNo!, invoicePrefix);

  /// Matched against the invoice items' normalized name snapshots.
  final String productQuery;

  /// Matched against the invoice's customer name, phone and account-number
  /// snapshots — one box for all three, as on the sale screen.
  final String customerQuery;

  /// Which button of the date-range selector is lit. The resolved dates live
  /// in [from] / [to]; this only remembers the user's choice.
  final ArchivePeriod preset;

  bool get isEmpty =>
      from == null && to == null && !hasSearch && status == ArchiveStatus.all;

  /// Whether a typed search is narrowing the list: a product, a customer or
  /// an invoice number.
  bool get hasSearch =>
      invoiceNo != null ||
      productQuery.trim().isEmpty == false ||
      customerQuery.trim().isEmpty == false;

  /// The list shows less than its period holds: a search, or the "Voided" /
  /// "Returns" filter. Deleting by period is not offered then — it would
  /// delete something other than what is on screen.
  bool get isNarrowed => hasSearch || status != ArchiveStatus.all;

  /// Just the period.
  ///
  /// Deleting is by PERIOD — a shop owner clearing "last year" does not
  /// expect whatever is still typed in the search box to quietly narrow it.
  /// The confirmation counts these criteria and the delete removes exactly
  /// them, so the number shown is always the number that goes.
  ArchiveFilter get datesOnly =>
      ArchiveFilter(from: from, to: to, preset: preset);

  ArchiveFilter copyWith({
    DateTime? Function()? from,
    DateTime? Function()? to,
    int? Function()? invoiceNo,
    String? Function()? invoicePrefix,
    String? productQuery,
    String? customerQuery,
    ArchivePeriod? preset,
    ArchiveStatus? status,
  }) =>
      ArchiveFilter(
        from: from != null ? from() : this.from,
        to: to != null ? to() : this.to,
        invoiceNo: invoiceNo != null ? invoiceNo() : this.invoiceNo,
        invoicePrefix:
            invoicePrefix != null ? invoicePrefix() : this.invoicePrefix,
        productQuery: productQuery ?? this.productQuery,
        customerQuery: customerQuery ?? this.customerQuery,
        preset: preset ?? this.preset,
        status: status ?? this.status,
      );

  @override
  bool operator ==(Object other) =>
      other is ArchiveFilter &&
      other.from == from &&
      other.to == to &&
      other.invoiceNo == invoiceNo &&
      other.invoicePrefix == invoicePrefix &&
      other.productQuery == productQuery &&
      other.customerQuery == customerQuery &&
      other.preset == preset &&
      other.status == status;

  @override
  int get hashCode => Object.hash(
        from,
        to,
        invoiceNo,
        invoicePrefix,
        productQuery,
        customerQuery,
        preset,
        status,
      );
}

/// How many invoices a range holds and what they came to, for the
/// confirmation of a range delete.
class ArchiveRangeSummary {
  const ArchiveRangeSummary({
    required this.count,
    required this.totalBaseMinor,
  });

  final int count;

  /// In the BASE currency, summed from each invoice's stored
  /// `total_base_minor` — the rate that was in force at the sale, not today's.
  final int totalBaseMinor;
}

/// Reads the invoice archive: filtered, paged lists and single invoices.
///
/// Every list query is bounded by LIMIT and ordered newest first on
/// `idx_invoices_created`, and nothing is filtered in Dart — this has to stay
/// smooth on a phone holding 50,000 invoices.
class ArchiveRepository {
  ArchiveRepository(this._db);

  final DatabaseExecutor _db;

  /// Rows per page. One screen plus a little, so scrolling reaches the next
  /// page before the list runs out.
  static const int pageSize = 30;

  /// Invoices deleted per transaction.
  ///
  /// Clearing 50,000 invoices as one statement holds the write lock for the
  /// whole of it, reports no progress and cannot be interrupted. In chunks
  /// of this size each transaction is short, the caller can show how far it
  /// has got, and a failure half way leaves a consistent database with the
  /// chunks that did land already gone.
  static const int deleteChunkSize = 2000;

  /// One page of the archive, newest first. Pass the previous page's last
  /// [ArchiveEntry.cursor] as [after] to get the page below it.
  ///
  /// [who] (app 1.4.5): only the invoices of one device and / or one user —
  /// the scope of whoever is signed in and what the filter bar chose
  /// (`ListFilter`; nothing = the query as it always was). [names]: each
  /// row also says who recorded it and who voided it (a shop with users).
  Future<List<ArchiveEntry>> page({
    ArchiveFilter filter = const ArchiveFilter(),
    ArchiveCursor? after,
    int limit = pageSize,
    ListFilter who = ListFilter.none,
    bool names = false,
  }) async {
    final (where, args) = _where(filter, who);
    if (after != null) {
      // Strictly "older than the last row shown": created_at alone is not
      // unique (two sales in the same millisecond), so the id breaks the tie
      // and no invoice is ever shown twice or skipped.
      where.add('(i.created_at < ? OR (i.created_at = ? AND i.id < ?))');
      final at = after.createdAt.toUtc().millisecondsSinceEpoch;
      args.addAll([at, at, after.id]);
    }
    final rows = await _db.rawQuery(
      'SELECT i.id, i.invoice_no, i.created_at, i.currency_code, '
      'i.total_minor, i.total_base_minor, i.customer_name, i.voided_at, '
      'i.series_prefix, '
      '(SELECT COUNT(*) FROM invoice_items it WHERE it.invoice_id = i.id) '
      'AS item_count, '
      '(SELECT COUNT(*) FROM invoice_returns rt WHERE rt.invoice_id = i.id) '
      'AS return_count'
      '${names ? _names : ''} '
      'FROM invoices i '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'ORDER BY i.created_at DESC, i.id DESC LIMIT ?',
      [...args, limit],
    );
    return rows.map(ArchiveEntry.fromRow).toList();
  }

  /// The ONE aggregate behind both the summary line and the delete
  /// confirmation: a count and a sum straight out of sqlite over
  /// `idx_invoices_created`. No invoice row is ever read into Dart for it.
  ///
  ///
  /// The COUNT is every invoice that matches — it is what a delete removes.
  /// The TOTAL leaves the voided ones out: a voided invoice sold nothing.
  ///
  /// Returned as text so a test can EXPLAIN exactly what runs.
  (String, List<Object?>) summaryQuery(
    ArchiveFilter filter, {
    ListFilter who = ListFilter.none,
  }) {
    final (where, args) = _where(filter, who);
    return (
      'SELECT COUNT(*) AS n, COALESCE(SUM(CASE WHEN i.voided_at IS NULL '
      'THEN i.total_base_minor ELSE 0 END), 0) AS total '
      'FROM invoices i '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
      args,
    );
  }

  /// How many invoices match [filter] and what they total in base currency
  /// — of the device and the user of [who] only (app 1.4.5), like the list
  /// the line stands above.
  Future<ArchiveRangeSummary> summary(
    ArchiveFilter filter, {
    ListFilter who = ListFilter.none,
  }) async {
    final (sql, args) = summaryQuery(filter, who: who);
    final rows = await _db.rawQuery(sql, args);
    final row = rows.first;
    return ArchiveRangeSummary(
      count: (row['n'] as int?) ?? 0,
      totalBaseMinor: (row['total'] as int?) ?? 0,
    );
  }

  /// How many invoices match [filter], counted in sqlite.
  /// When the newest invoice was made; null for an empty archive.
  Future<DateTime?> newestInvoiceAt() async {
    final rows = await _db.rawQuery('SELECT MAX(created_at) AS at FROM invoices');
    final at = rows.first['at'] as int?;
    return at == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toLocal();
  }

  Future<int> countMatching(ArchiveFilter filter) async {
    final (where, args) = _where(filter);
    return Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT COUNT(*) FROM invoices i '
            '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}',
            args,
          ),
        ) ??
        0;
  }

  /// "This invoice still carries a debt": a DEBT entry of the ledger points
  /// at it and was not cancelled. [alias] is the invoice. Served by
  /// `idx_debt_invoice`.
  static String _carriesDebt(String alias) =>
      'EXISTS (SELECT 1 FROM debt_transactions dt '
      "WHERE dt.invoice_id = $alias.id AND dt.type = 'DEBT' "
      'AND NOT EXISTS (SELECT 1 FROM debt_transactions rv '
      'WHERE rv.reverses_id = dt.id))';

  /// How many of the invoices matching [filter] carry a debt — what the
  /// delete confirmation tells the user before they go. Deleting them never
  /// deletes or changes the debts: each ledger entry keeps its amount and
  /// the invoice NUMBER, and only loses the link to the invoice row
  /// (ON DELETE SET NULL).
  Future<int> countCarryingDebt(ArchiveFilter filter) async {
    final (where, args) = _where(filter);
    where.add(_carriesDebt('i'));
    return Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT COUNT(*) FROM invoices i WHERE ${where.join(' AND ')}',
            args,
          ),
        ) ??
        0;
  }

  /// Whether invoice [id] carries a debt (see [countCarryingDebt]).
  Future<bool> invoiceCarriesDebt(int id) async {
    final rows = await _db.rawQuery(
      'SELECT 1 FROM invoices i WHERE i.id = ? AND ${_carriesDebt('i')}',
      [id],
    );
    return rows.isNotEmpty;
  }

  /// Deletes up to [limit] of the invoices matching [filter], in one
  /// statement — and therefore one transaction. Returns how many went.
  ///
  /// The rows are chosen by the SAME criteria as the list and the summary,
  /// never by the ids a screen happens to have loaded, so what the
  /// confirmation counted is exactly what goes.
  ///
  /// Returned as text so a test can EXPLAIN exactly what runs.
  (String, List<Object?>) deleteChunkQuery(
    ArchiveFilter filter, {
    int limit = deleteChunkSize,
  }) {
    final (where, args) = _where(filter);
    return (
      'DELETE FROM invoices WHERE id IN ('
      'SELECT i.id FROM invoices i '
      '${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
      'LIMIT ?)',
      [...args, limit],
    );
  }

  /// Runs one [deleteChunkQuery]. The items of every deleted invoice go with
  /// it (ON DELETE CASCADE) and sold voucher codes only lose their
  /// `invoice_id` link (ON DELETE SET NULL), keeping their sale snapshots.
  ///
  /// A CLIENT of a shop never deletes invoices ([_clientNeverDeletes]).
  Future<int> deleteMatchingChunk(
    ArchiveFilter filter, {
    int limit = deleteChunkSize,
  }) async {
    await _clientNeverDeletes();
    final (sql, args) = deleteChunkQuery(filter, limit: limit);
    return ActivityLog.atomic(_db, (db) async {
      // Which ones, for the activity log: the same choice, read first.
      final of = await db.rawQuery(
        'SELECT COUNT(*) AS n, SUM(total_base_minor) AS total, '
        'MIN(created_at) AS first, MAX(created_at) AS last '
        '${sql.substring('DELETE '.length)}',
        args,
      );
      final gone = await db.rawDelete(sql, args);
      if (gone > 0) {
        await AuditRepository(db).log(
          AuditAction.invoiceDelete,
          details: {
            'invoices': gone,
            'amount': of.first['total'],
            'from_at': of.first['first'],
            'to_at': of.first['last'],
          },
        );
      }
      return gone;
    });
  }

  /// SEVERAL DEVICES (app 1.4a): invoices are deleted on the Hub only. A
  /// client holds a copy of the shop's invoices and its own unsent sales:
  /// deleting either here would be undone by the next sync, or lose a sale
  /// the Hub never saw. Throws [HubOnlyException] before anything is
  /// touched; nothing on every other device.
  Future<void> _clientNeverDeletes() async {
    if (await SyncRepository(_db).role() == DeviceRole.client) {
      throw const HubOnlyException(HubOnlyReason.deleteInvoices);
    }
  }

  /// The whole invoice with its items, for the detail / reprint screen.
  Future<Invoice?> getById(int id) async {
    final rows = await _db.query(
      'invoices',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final items = await _db.query(
      'invoice_items',
      where: 'invoice_id = ?',
      whereArgs: [id],
      orderBy: 'sort_order ASC, id ASC',
    );
    return Invoice.fromMap(
      rows.first,
      items: items.map(InvoiceItem.fromMap).toList(),
    );
  }

  /// Deletes one invoice and returns whether it was there.
  ///
  /// Its items go with it (ON DELETE CASCADE). The invoice counter, the
  /// products it sold — including the ones type-to-sell created — and the
  /// voucher codes it sold all stay: the voucher rows keep their own sale
  /// snapshots and only lose the `invoice_id` link (ON DELETE SET NULL).
  ///
  /// A CLIENT of a shop never deletes invoices ([_clientNeverDeletes]).
  Future<bool> deleteInvoice(int id) async {
    await _clientNeverDeletes();
    return ActivityLog.atomic(_db, (db) async {
      final row = await ActivityLog.row(db, 'invoices', id);
      if (row == null) return false;
      await db.delete('invoices', where: 'id = ?', whereArgs: [id]);
      await AuditRepository(db).log(
        AuditAction.invoiceDelete,
        customerId: row['customer_id'] as int?,
        details: {
          'invoice_no': row['invoice_no'],
          'amount': row['total_base_minor'],
          'customer': row['customer_name'],
          'from_at': row['created_at'],
          'voided': row['voided_at'] == null ? null : 1,
        },
      );
      return true;
    });
  }

  /// Who recorded an invoice and who voided it, by name: two more columns
  /// of [page] (see `RowAuthor`).
  static final String _names = '${RowAuthor.select('i.created_by_user_id')}'
      '${RowAuthor.select('i.voided_by_user_id', as: 'voided_by_name')}';

  /// Who recorded invoice [id] and who voided it, by name — for the
  /// invoice's own page in a shop with users (app 1.4.5). Nulls where
  /// nobody was signed in, and for an invoice that is gone.
  Future<({String? recordedBy, String? voidedBy})> authorsOf(int id) async {
    final rows = await _db.rawQuery(
      'SELECT i.id$_names FROM invoices i WHERE i.id = ? LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return (recordedBy: null, voidedBy: null);
    return (
      recordedBy: rows.first[RowAuthor.column] as String?,
      voidedBy: rows.first['voided_by_name'] as String?,
    );
  }

  /// The user who made the sale of invoice [id]; null = nobody was signed
  /// in (or it is not there).
  Future<int?> soldBy(int id) async {
    final rows = await _db.rawQuery(
      'SELECT created_by_user_id FROM invoices WHERE id = ?',
      [id],
    );
    return rows.isEmpty ? null : rows.first['created_by_user_id'] as int?;
  }

  /// WHETHER INVOICE [id] IS ONE [who] COVERS (app 1.4.5): what stands in
  /// front of opening a single invoice — from a search, a customer's page,
  /// a ledger entry, a card code — for a user who sees only their own
  /// invoices or only this device's. An invoice that is not there at all
  /// is not refused here: the screen says it is gone.
  Future<bool> covers(int id, ListFilter who) async {
    if (who.isNone) return true;
    final rows = await _db.rawQuery(
      'SELECT 1 FROM invoices i WHERE i.id = ?${who.invoices('i')} LIMIT 1',
      [id],
    );
    if (rows.isNotEmpty) return true;
    final there = await _db.rawQuery(
      'SELECT 1 FROM invoices WHERE id = ? LIMIT 1',
      [id],
    );
    return there.isEmpty;
  }

  (List<String>, List<Object?>) _where(
    ArchiveFilter filter, [
    ListFilter who = ListFilter.none,
  ]) {
    final where = <String>[];
    final args = <Object?>[];
    // Whose invoices (app 1.4.5): nothing for the whole shop.
    final whose = ListFilter.condition(who.invoices('i'));
    if (whose != null) where.add(whose);

    final from = filter.from;
    if (from != null) {
      where.add('i.created_at >= ?');
      args.add(from.toUtc().millisecondsSinceEpoch);
    }
    final to = filter.to;
    if (to != null) {
      where.add('i.created_at < ?');
      args.add(to.toUtc().millisecondsSinceEpoch);
    }
    final invoiceNo = filter.invoiceNo;
    if (invoiceNo != null) {
      // By the number the papers carry — the one in the device's own
      // series (`idx_invoices_series`), never the stored one: two devices
      // may both have an invoice 123, and both are found.
      where.add('i.series_no = ?');
      args.add(invoiceNo);
      // "B-123": of the device whose numbers are shown with that prefix
      // only.
      final (sql, prefixArgs) = prefixCondition(
        filter.typedNumber!,
        prefix: 'i.series_prefix',
        number: 'i.invoice_no',
      );
      if (sql != null) {
        where.add(sql);
        args.addAll(prefixArgs);
      }
    }
    switch (filter.status) {
      case ArchiveStatus.all:
        break;
      case ArchiveStatus.voided:
        where.add('i.voided_at IS NOT NULL');
      case ArchiveStatus.returns:
        where.add('EXISTS (SELECT 1 FROM invoice_returns rt '
            'WHERE rt.invoice_id = i.id)');
    }

    // Products are searched through the ITEMS' normalized snapshots, so an
    // invoice is found by what it sold even after that product was renamed,
    // deactivated or deleted — and an item that never became a product is
    // found just the same.
    final product = normalizeName(filter.productQuery);
    if (product.isNotEmpty) {
      where.add(
        'EXISTS (SELECT 1 FROM invoice_items it WHERE it.invoice_id = i.id '
        "AND it.product_name_norm LIKE ? ESCAPE '!')",
      );
      args.add('%${escapeLike(product)}%');
    }

    // One box, three snapshots: a name, a phone, or a card/account number.
    // Each goes through its own column's normalizer, so Arabic-Indic digits
    // find a phone and "0011-2233" finds an account number.
    final customer = filter.customerQuery.trim();
    if (customer.isNotEmpty) {
      final clauses = <String>[];
      final name = normalizeName(customer);
      if (name.isNotEmpty) {
        clauses.add("i.customer_name_norm LIKE ? ESCAPE '!'");
        args.add('%${escapeLike(name)}%');
      }
      final phone = normalizePhone(customer);
      if (phone.isNotEmpty) {
        clauses.add("i.customer_phone_norm LIKE ? ESCAPE '!'");
        args.add('%${escapeLike(phone)}%');
      }
      final account = normalizeCode(customer);
      if (account.isNotEmpty) {
        clauses.add("i.account_number_norm LIKE ? ESCAPE '!'");
        args.add('%${escapeLike(account)}%');
      }
      if (clauses.isNotEmpty) where.add('(${clauses.join(' OR ')})');
    }

    return (where, args);
  }

  /// Makes a user-typed string safe inside a LIKE pattern: `%`, `_` and the
  /// escape character itself are literal text, not wildcards. Paired with
  /// `ESCAPE '!'` in every LIKE above.
  static String escapeLike(String value) => value
      .replaceAll('!', '!!')
      .replaceAll('%', '!%')
      .replaceAll('_', '!_');

  /// THE PREFIX HALF OF A SEARCH BY NUMBER (app 1.4.1): the condition that
  /// a document — its stamped prefix is the SQL [prefix], its stored number
  /// the SQL [number] — is SHOWN with the prefix that was [typed]: its own,
  /// or the stand-in of a device that stamped none ("D2", `shownPrefixOf`).
  /// (null, nothing) when no prefix was typed: the number alone finds it on
  /// every device.
  static (String?, List<Object?>) prefixCondition(
    TypedDocumentNumber typed, {
    required String prefix,
    required String number,
  }) {
    final wanted = typed.prefix;
    if (wanted == null) return (null, const []);
    final device = typed.fallbackDevice;
    return device == null
        ? ('UPPER($prefix) = ?', [wanted])
        : (
            "(UPPER($prefix) = ? OR (IFNULL($prefix, '') = '' "
                'AND $number / $deviceNumberSpan = ?))',
            [wanted, device],
          );
  }
}
