import 'package:sqflite/sqflite.dart';

import '../../core/format/series_number.dart';
import '../db/sync_schema.dart';

/// The documents that carry a number of a device's own series.
enum DocumentKind {
  invoice('invoices', 'invoice_no', 'invoice_no'),
  saleReturn('invoice_returns', 'return_no', 'return_no'),
  receipt('debt_transactions', 'receipt_no', 'receipt_no'),
  shift('shifts', 'shift_no', 'shift_no');

  const DocumentKind(this.table, this.column, this.auditKey);

  /// Where the document is and the column its STORED number is in.
  final String table;
  final String column;

  /// The key the audit log keeps the stored number of such a document
  /// under (`audit_log.details`).
  final String auditKey;
}

/// THE PREFIX OF A DOCUMENT THAT IS ONLY KNOWN BY ITS NUMBER (app 1.4.1).
///
/// A document is shown as "B-17": its number in its device's own series,
/// with the prefix THAT device stamped on it (`series_prefix`). Whoever
/// holds the document has both (`Invoice.seriesPrefix`, …). Three places
/// hold only the stored number — a line of the audit log, a sold card code
/// (`voucher_codes.sold_invoice_no`), a ledger entry naming the invoice a
/// return came from — and showed the bare series number: "Invoice no. 17",
/// which in a shop with several devices is two or three different papers.
///
/// HOW IT IS FOUND, in this order:
///
/// 1. THE DOCUMENT ITSELF, by its stored number: what it was stamped with.
///    A document that was given no prefix says "none" — its number is
///    shown as it was printed.
/// 2. THE DOCUMENT IS GONE (an invoice deleted from the archive; the card
///    code and the audit line outlive it): the NEAREST document of the same
///    device, the one before it first. A device changes its prefix once in
///    years, so its neighbour was stamped with the same one — also in a
///    shop that set a prefix only later: its old numbers stay bare.
/// 3. THE DEVICE HAS NO SUCH DOCUMENT AT ALL: the prefix the device has
///    today — this device's own (`local_state`), another device's as the
///    shop's list of devices knows it.
///
/// On top of all three, `shownPrefixOf`: a device other than the shop's
/// first never shows a bare number.
///
/// Reads only. SQLite 3.9: plain scalar subqueries.
class DocumentPrefixRepository {
  DocumentPrefixRepository(this._db);

  final DatabaseExecutor _db;

  /// Numbers looked up in one statement (a compound SELECT has a limit).
  static const int _chunk = 100;

  /// THE SQL of the three steps above for the document of [kind] stored
  /// under [number] (an SQL expression: a column, a literal): its prefix,
  /// '' = none. NULL when [number] is NULL.
  ///
  /// Each step is one seek in the unique index of the number.
  static String sql(DocumentKind kind, String number) {
    const span = deviceNumberSpan;
    final table = kind.table;
    final column = kind.column;
    // The first number of the block of the device [number] belongs to.
    final first = '($number - $number % $span)';
    return 'CASE WHEN $number IS NULL THEN NULL ELSE COALESCE('
        // 1 and 2: the document itself, else the one before it.
        "(SELECT IFNULL(dp.series_prefix, '') FROM $table dp "
        'WHERE dp.$column <= $number AND dp.$column >= $first '
        'ORDER BY dp.$column DESC LIMIT 1), '
        // 2: else the one after it.
        "(SELECT IFNULL(dp.series_prefix, '') FROM $table dp "
        'WHERE dp.$column > $number AND dp.$column < $first + $span '
        'ORDER BY dp.$column ASC LIMIT 1), '
        // 3: the device as it is known today.
        'CASE WHEN $number / $span = ${SyncSchema.deviceNoSql} '
        'THEN (SELECT number_prefix FROM local_state WHERE id = 1) '
        'ELSE (SELECT dv.prefix FROM devices dv '
        'WHERE dv.device_no = $number / $span) END, '
        "'') END";
  }

  /// The prefixes of the documents stored under these numbers.
  Future<DocumentPrefixes> resolve({
    Iterable<int> invoices = const [],
    Iterable<int> returns = const [],
    Iterable<int> receipts = const [],
    Iterable<int> shifts = const [],
  }) async {
    final found = <DocumentKind, Map<int, String>>{};
    final wanted = <DocumentKind, Set<int>>{
      DocumentKind.invoice: invoices.toSet(),
      DocumentKind.saleReturn: returns.toSet(),
      DocumentKind.receipt: receipts.toSet(),
      DocumentKind.shift: shifts.toSet(),
    };
    for (final MapEntry(key: kind, value: numbers) in wanted.entries) {
      if (numbers.isEmpty) continue;
      final of = found[kind] = <int, String>{};
      final list = numbers.toList();
      for (var at = 0; at < list.length; at += _chunk) {
        final end = at + _chunk < list.length ? at + _chunk : list.length;
        // Integers out of the app's own rows, written as literals: the
        // expression names its number eight times.
        final values = [
          for (var i = at; i < end; i++)
            i == at ? 'SELECT ${list[i]} AS v' : 'SELECT ${list[i]}',
        ].join(' UNION ALL ');
        final rows = await _db.rawQuery(
          'SELECT n.v AS v, ${sql(kind, 'n.v')} AS prefix '
          'FROM ($values) n',
        );
        for (final row in rows) {
          of[row['v'] as int] = (row['prefix'] as String?) ?? '';
        }
      }
    }
    return DocumentPrefixes._(found);
  }

  /// The prefix of ONE document; null = none.
  Future<String?> of(DocumentKind kind, int storedNumber) async {
    final rows = await _db.rawQuery(
      'SELECT ${sql(kind, '$storedNumber')} AS prefix',
    );
    return shownPrefixOf(rows.first['prefix'] as String?, storedNumber);
  }
}

/// What [DocumentPrefixRepository.resolve] found.
class DocumentPrefixes {
  const DocumentPrefixes._(this._found);

  /// Nothing was looked up: every number answers by its device alone.
  const DocumentPrefixes.none() : _found = const {};

  final Map<DocumentKind, Map<int, String>> _found;

  /// The prefix the document of [kind] stored under [storedNumber] is shown
  /// with; null = none (and no number, no prefix).
  String? of(DocumentKind kind, int? storedNumber) => storedNumber == null
      ? null
      : shownPrefixOf(_found[kind]?[storedNumber], storedNumber);
}
